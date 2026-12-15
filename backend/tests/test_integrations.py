"""Phase 8: M-Pesa Daraja, report exports and SMS/WhatsApp reminders."""

from __future__ import annotations

import io
import json
from uuid import UUID, uuid4
import zipfile

from fastapi import HTTPException
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select

from app import mpesa, reminders
from app.exports import build_pdf, build_xlsx
from app.main import app
from app.models import (
    Audit,
    Member,
    MpesaRequest,
    Notification,
    User,
)
from app.mpesa import normalize_ke_phone
from app.notifications_worker import today_nairobi

DEBTS = "/api/v1/debts"
REPORTS = "/api/v1/reports"
MPESA_CALLBACK = "/api/v1/mpesa/callback"
REMINDERS = "/api/v1/reminders"

MPESA_ENV = dict(
    MPESA_ENV="sandbox",
    MPESA_CONSUMER_KEY="consumer-key",
    MPESA_CONSUMER_SECRET="consumer-secret",
    MPESA_SHORTCODE="174379",
    MPESA_PASSKEY="passkey",
    MPESA_CALLBACK_URL="https://example.test/api/v1/mpesa/callback",
    MPESA_CALLBACK_TOKEN="callback-token",
    MPESA_VERIFY_QUERY="false",
)


@pytest.fixture
def mpesa_env(monkeypatch):
    for key, value in MPESA_ENV.items():
        monkeypatch.setenv(key, value)
    calls: list[dict] = []

    def initiate(cfg, phone, amount, ref, desc):
        calls.append(dict(phone=phone, amount=amount, ref=ref, desc=desc))
        return {
            "ResponseCode": "0",
            "ResponseDescription": "Success",
            "MerchantRequestID": "merchant-1",
            "CheckoutRequestID": f"ws_CO_{len(calls)}",
        }

    monkeypatch.setattr(mpesa, "_initiate_stk_push", initiate)
    return calls


def make_debt(client, amount=5000, name="John", phone="", customer=None):
    """Create a credit sale and return (debt_path, customer_id)."""
    if customer is None:
        customer = client.post(
            "/api/v1/customers", json=dict(name=name, phone=phone)
        ).json()
    product = client.post(
        "/api/v1/products",
        json=dict(
            name=f"Rice {uuid4()}",
            category="Shop",
            price=200,
            cost=140,
            threshold=1,
            quantity=100,
            unit="kg",
        ),
    ).json()
    qty = int(amount) // 200
    sale = client.post(
        "/api/v1/sales",
        headers={"Idempotency-Key": str(uuid4())},
        json=dict(
            customer_id=customer["id"],
            sale_type="CREDIT",
            items=[dict(product_id=product["id"], quantity=qty, unit="kg")],
        ),
    )
    assert sale.status_code == 201, sale.text
    debt = client.get(
        DEBTS, params={"status": "UNPAID", "customer_id": customer["id"]}
    ).json()[0]
    assert debt["balance"] == debt["original_amount"]
    return DEBTS + "/" + debt["id"], customer["id"]


@pytest.fixture
def debt(registered):
    path, customer_id = make_debt(registered)
    return dict(path=path, customer_id=customer_id)


def stk(client, path, amount, key, phone="0712345678"):
    return client.post(
        path + "/mpesa-stk",
        json=dict(phone=phone, amount=amount),
        headers={"Idempotency-Key": key},
    )


def callback_body(checkout="ws_CO_1", code=0, amount=1500, receipt="QK123", desc="ok"):
    stk_callback: dict = dict(
        MerchantRequestID="merchant-1",
        CheckoutRequestID=checkout,
        ResultCode=code,
        ResultDesc=desc,
    )
    if code == 0:
        stk_callback["CallbackMetadata"] = dict(
            Item=[
                dict(Name="Amount", Value=amount),
                dict(Name="MpesaReceiptNumber", Value=receipt),
            ]
        )
    return dict(Body=dict(stkCallback=stk_callback))


def send_callback(client, token, **kwargs):
    return client.post(
        MPESA_CALLBACK, params=dict(token=token), json=callback_body(**kwargs)
    )


# --- phone normalisation -----------------------------------------------------


@pytest.mark.parametrize(
    "raw,expected",
    [
        ("0712345678", "254712345678"),
        ("+254712345678", "254712345678"),
        ("254 712 345 678", "254712345678"),
        ("0112345678", "254112345678"),
    ],
)
def test_normalize_phone(raw, expected):
    assert normalize_ke_phone(raw) == expected


@pytest.mark.parametrize("raw", ["", "0712345", "0812345678", "abc"])
def test_normalize_phone_rejects(raw):
    with pytest.raises(HTTPException) as exc:
        normalize_ke_phone(raw)
    assert exc.value.status_code == 422


def test_callback_url_encodes_token():
    cfg = dict(callback_url="https://example.test/cb", callback_token="a&b c")
    assert mpesa._callback_url(cfg) == "https://example.test/cb?token=a%26b%20c"


# --- M-Pesa ------------------------------------------------------------------


def test_mpesa_status_reflects_configuration(registered, monkeypatch):
    for key in MPESA_ENV:
        monkeypatch.delenv(key, raising=False)
    res = registered.get("/api/v1/mpesa/status")
    assert res.status_code == 200
    assert res.json() == dict(configured=False, environment="sandbox")

    for key, value in MPESA_ENV.items():
        monkeypatch.setenv(key, value)
    assert registered.get("/api/v1/mpesa/status").json()["configured"] is True


def test_stk_push_idempotency_and_callback(registered, debt, mpesa_env, db):
    first = stk(registered, debt["path"], "1500.00", "stk-1")
    assert first.status_code == 201, first.text
    request = first.json()
    assert request["status"] == "PENDING"
    assert request["phone"] == "254712345678"
    assert request["amount"] == "1500.00"
    assert request["checkout_request_id"] == "ws_CO_1"

    repeat = stk(registered, debt["path"], "1500.00", "stk-1")
    assert repeat.status_code == 201
    assert repeat.json()["id"] == request["id"]
    assert len(mpesa_env) == 1  # provider called exactly once

    changed = stk(registered, debt["path"], "1000.00", "stk-1")
    assert changed.status_code == 409

    assert send_callback(registered, "wrong", checkout="ws_CO_1").status_code == 403

    confirmed = send_callback(registered, "callback-token", checkout="ws_CO_1")
    assert confirmed.status_code == 200
    assert confirmed.json()["ResultCode"] == 0

    detail = registered.get(debt["path"]).json()
    assert detail["status"] == "PARTIALLY_PAID"
    assert detail["balance"] == "3500.00"
    assert detail["amount_paid"] == "1500.00"
    assert len(detail["payments"]) == 1
    payment = detail["payments"][0]
    assert payment["method"] == "MPESA"
    assert payment["reference"] == "QK123"
    assert payment["verification"] == "PROVIDER_VERIFIED"

    stored = db.execute(
        select(MpesaRequest.status, MpesaRequest.payment_id).where(
            MpesaRequest.id == UUID(request["id"])
        )
    ).one()
    assert stored.status == "CONFIRMED"
    assert stored.payment_id == UUID(payment["id"])

    assert db.scalar(
        select(Notification.id).where(
            Notification.kind == "NEW_REPAYMENT",
            Notification.dedupe_key == "repayment:" + payment["id"],
        )
    )
    assert db.scalar(
        select(Audit.id).where(
            Audit.action
            == f"mpesa.confirmed:{request['id']}:QK123:1500.00"
        )
    )

    # A duplicate provider callback must not pay the debt twice.
    assert send_callback(registered, "callback-token", checkout="ws_CO_1").is_success
    assert len(registered.get(debt["path"]).json()["payments"]) == 1
    assert registered.get(debt["path"]).json()["balance"] == "3500.00"


def test_stk_push_can_settle_debt(registered, debt, mpesa_env):
    assert stk(registered, debt["path"], "5000.00", "settle").is_success
    assert send_callback(
        registered, "callback-token", checkout="ws_CO_1", amount=5000
    ).is_success
    detail = registered.get(debt["path"]).json()
    assert detail["status"] == "PAID"
    assert detail["balance"] == "0.00"
    assert detail["payments"][0]["verification"] == "PROVIDER_VERIFIED"


def test_stk_push_validation(registered, debt, mpesa_env):
    assert stk(registered, debt["path"], "5000.01", "too-much").status_code == 422
    assert stk(registered, debt["path"], "1500.50", "decimals").status_code == 422
    assert stk(registered, debt["path"], "0", "zero").status_code == 422
    assert (
        stk(registered, debt["path"], "100", "bad-phone", phone="123").status_code
        == 422
    )
    assert mpesa_env == []

    missing = registered.post(
        debt["path"] + "/mpesa-stk",
        json=dict(phone="0712345678", amount="100.00"),
    )
    assert missing.status_code == 422


def test_stk_push_requires_provider_configuration(registered, debt, monkeypatch):
    for key in MPESA_ENV:
        monkeypatch.delenv(key, raising=False)
    assert stk(registered, debt["path"], "100.00", "no-config").status_code == 503


def test_stk_push_roles(registered, debt, mpesa_env, db, data):
    change = Member.__table__.update().where(
        Member.user_id
        == select(User.id).filter_by(email=data["email"]).scalar_subquery()
    )
    db.execute(change.values(role="Storekeeper"))
    assert stk(registered, debt["path"], "100.00", "storekeeper").status_code == 403
    db.execute(change.values(role="Cashier"))
    assert stk(registered, debt["path"], "100.00", "cashier").is_success


def test_callback_reconciliation_and_failures(registered, debt, mpesa_env):
    assert stk(registered, debt["path"], "1500.00", "mismatch").is_success
    assert send_callback(
        registered, "callback-token", checkout="ws_CO_1", amount=1499
    ).is_success
    detail = registered.get(debt["path"]).json()
    assert detail["payments"] == []
    requests = registered.get(debt["path"] + "/mpesa-requests").json()
    assert requests[0]["status"] == "RECONCILE_REQUIRED"

    assert stk(registered, debt["path"], "1500.00", "cancelled").is_success
    assert send_callback(
        registered, "callback-token", checkout="ws_CO_2", code=1032, desc="Cancelled"
    ).is_success
    requests = registered.get(debt["path"] + "/mpesa-requests").json()
    statuses = {row["checkout_request_id"]: row["status"] for row in requests}
    assert statuses["ws_CO_2"] == "CANCELLED"

    # Unknown checkout IDs are acknowledged so the provider stops retrying.
    assert send_callback(registered, "callback-token", checkout="unknown").status_code == 200


def test_callback_requires_token(registered, debt, mpesa_env):
    assert registered.post(MPESA_CALLBACK, json=callback_body()).status_code == 403
    assert send_callback(registered, "wrong").status_code == 403


def test_mpesa_requests_are_business_scoped(registered, debt, mpesa_env, data):
    assert stk(registered, debt["path"], "100.00", "scoped").is_success
    other = TestClient(app, base_url="https://testserver")
    other.post(
        "/api/v1/auth/register", json={**data, "email": f"{uuid4()}@example.com"}
    )
    assert other.get(debt["path"] + "/mpesa-requests").status_code == 404


# --- exports -----------------------------------------------------------------


def seed_report_data(client):
    product = client.post(
        "/api/v1/products",
        json=dict(
            name="Sugar",
            category="Food",
            unit="kg",
            price="180.00",
            cost="140.00",
            quantity="50",
            threshold="10",
        ),
    ).json()
    customer = client.post(
        "/api/v1/customers",
        json=dict(name="=cmd|'/C calc'!A0", phone="0712345678"),
    ).json()
    sale = client.post(
        "/api/v1/sales",
        json=dict(
            sale_type="CREDIT",
            customer_id=customer["id"],
            items=[dict(product_id=product["id"], quantity="5", unit="kg")],
        ),
        headers={"Idempotency-Key": str(uuid4())},
    )
    assert sale.status_code == 201, sale.text
    debt = client.get(DEBTS).json()[0]
    repay = client.post(
        DEBTS + "/" + debt["id"] + "/payments",
        json=dict(amount="100.00", method="CASH"),
        headers={"Idempotency-Key": str(uuid4())},
    )
    assert repay.status_code == 201, repay.text
    return product, customer


def test_pdf_and_xlsx_exports(registered, db):
    seed_report_data(registered)
    today = today_nairobi().isoformat()

    pdf = registered.get(
        REPORTS + "/sales/export",
        params=dict(format="pdf", period="daily", start=today, end=today),
    )
    assert pdf.status_code == 200, pdf.text
    assert pdf.headers["content-type"] == "application/pdf"
    assert "attachment; filename=" in pdf.headers["content-disposition"]
    assert pdf.content.startswith(b"%PDF-1.4")
    assert pdf.content.rstrip().endswith(b"%%EOF")
    assert db.scalar(
        select(Audit.id).where(Audit.action == "report.exported:sales:pdf")
    )

    xlsx = registered.get(
        REPORTS + "/debts/export",
        params=dict(format="xlsx"),
    )
    assert xlsx.status_code == 200, xlsx.text
    assert xlsx.headers["content-type"].startswith(
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    )
    with zipfile.ZipFile(io.BytesIO(xlsx.content)) as book:
        names = set(book.namelist())
        assert {"xl/workbook.xml", "xl/worksheets/sheet1.xml"} <= names
        sheet = book.read("xl/worksheets/sheet1.xml").decode("utf-8")
        # Spreadsheet formula injection is neutralised, not executed.
        assert "'=cmd|'/C calc'!A0" in sheet
    assert db.scalar(
        select(Audit.id).where(Audit.action == "report.exported:debts:xlsx")
    )


def test_export_role_rules(registered, db, data):
    seed_report_data(registered)
    change = Member.__table__.update().where(
        Member.user_id
        == select(User.id).filter_by(email=data["email"]).scalar_subquery()
    )

    db.execute(change.values(role="Storekeeper"))
    assert registered.get(REPORTS + "/inventory/export").status_code == 200
    assert registered.get(REPORTS + "/sales/export").status_code == 403
    assert registered.get(REPORTS + "/debts/export").status_code == 403

    db.execute(change.values(role="Cashier"))
    assert registered.get(REPORTS + "/inventory/export").status_code == 403
    assert registered.get(REPORTS + "/sales/export").status_code == 403

    db.execute(change.values(role="Manager"))
    for report in ("sales", "debts", "inventory", "borrowings", "repayments"):
        assert registered.get(f"{REPORTS}/{report}/export").status_code == 200


def test_unknown_report_export_is_rejected(registered):
    assert registered.get(REPORTS + "/nope/export").status_code == 422


def test_export_builders_handle_empty_and_multipage_data():
    pdf = build_pdf("Title", "Subtitle", ["A", "B"], [])
    assert pdf.startswith(b"%PDF-1.4") and pdf.rstrip().endswith(b"%%EOF")
    many = [[str(i), "x" * 40] for i in range(200)]
    multipage = build_pdf("Title", "Subtitle", ["A", "B"], many)
    assert multipage.count(b"/Type /Page ") > 1

    book = build_xlsx("Bad/Name:[]", ["A"], [["=1+1"]])
    with zipfile.ZipFile(io.BytesIO(book)) as archive:
        workbook = archive.read("xl/workbook.xml").decode("utf-8")
        sheet = archive.read("xl/worksheets/sheet1.xml").decode("utf-8")
    assert "BadName" in workbook
    assert "'=1+1" in sheet


# --- reminders ---------------------------------------------------------------


def set_phone(client, customer_id, phone="0712345678", name="John"):
    res = client.put(
        "/api/v1/customers/" + customer_id, json=dict(name=name, phone=phone)
    )
    assert res.status_code == 200, res.text


def send_reminder(client, kind, entity_id, channel="SMS"):
    return client.post(
        REMINDERS + "/send",
        json=dict(kind=kind, entity_id=entity_id, channel=channel),
    )


def test_reminder_requires_phone(registered, debt, monkeypatch):
    for key, value in {
        "SMS_PROVIDER": "none",
        "WHATSAPP_WEBHOOK_URL": "",
        "SMS_WEBHOOK_URL": "",
    }.items():
        monkeypatch.setenv(key, value)
    status = registered.get(REMINDERS + "/status").json()
    assert status == dict(sms=False, whatsapp=False)

    res = send_reminder(registered, "OVERDUE_DEBT", debt["path"].split("/")[-1])
    assert res.status_code == 422
    assert "phone" in res.json()["detail"].lower()


def test_reminder_unconfigured_and_deduplicated(registered, debt, monkeypatch):
    set_phone(registered, debt["customer_id"])
    monkeypatch.setenv("SMS_PROVIDER", "none")
    monkeypatch.setenv("SMS_WEBHOOK_URL", "")

    entity = debt["path"].split("/")[-1]
    first = send_reminder(registered, "OVERDUE_DEBT", entity)
    assert first.status_code == 201, first.text
    assert first.json()["status"] == "SKIPPED_UNCONFIGURED"
    assert first.json()["channel"] == "SMS"
    assert first.json()["customer_name"] == "John"

    again = send_reminder(registered, "OVERDUE_DEBT", entity)
    assert again.status_code == 409

    whatsapp = send_reminder(registered, "OVERDUE_DEBT", entity, "WHATSAPP")
    assert whatsapp.status_code == 201
    assert whatsapp.json()["status"] == "SKIPPED_UNCONFIGURED"

    listed = registered.get(REMINDERS).json()
    assert len(listed) == 2
    assert all(row["status"] == "SKIPPED_UNCONFIGURED" for row in listed)


class FakeResponse:
    def __init__(self, payload: dict):
        self.payload = payload

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def read(self) -> bytes:
        return json.dumps(self.payload).encode("utf-8")


def test_reminder_provider_delivery(registered, debt, monkeypatch):
    set_phone(registered, debt["customer_id"])
    monkeypatch.setenv("SMS_PROVIDER", "webhook")
    monkeypatch.setenv("SMS_WEBHOOK_URL", "https://sms.example.test/send")
    monkeypatch.setenv("SMS_WEBHOOK_TOKEN", "token")
    sent: list[dict] = []

    def urlopen(request, timeout=0):
        sent.append(dict(url=request.full_url, body=request.data))
        return FakeResponse(dict(id="provider-ref-1"))

    monkeypatch.setattr(reminders.urllib.request, "urlopen", urlopen)

    entity = debt["path"].split("/")[-1]
    row = send_reminder(registered, "OVERDUE_DEBT", entity).json()
    assert row["status"] == "SENT"
    assert row["provider_ref"] == "provider-ref-1"
    assert row["recipient"] == "254712345678"
    assert "friendly reminder" in row["message"]
    assert sent and sent[0]["url"] == "https://sms.example.test/send"
    assert b"KSh" in sent[0]["body"]

    assert registered.get(REMINDERS + "/status").json()["sms"] is True


def test_reminder_failed_provider_is_logged(registered, debt, monkeypatch):
    set_phone(registered, debt["customer_id"])
    monkeypatch.setenv("SMS_PROVIDER", "africastalking")
    monkeypatch.setenv("AT_USERNAME", "user")
    monkeypatch.setenv("AT_API_KEY", "key")
    monkeypatch.setattr(
        reminders.urllib.request,
        "urlopen",
        lambda *a, **k: FakeResponse(
            {"SMSMessageData": {"Recipients": [{"status": "Failed"}]}}
        ),
    )
    entity = debt["path"].split("/")[-1]
    row = send_reminder(registered, "OVERDUE_DEBT", entity).json()
    assert row["status"] == "FAILED"
    assert row["error"]


def test_reminder_twilio_delivery(registered, debt, monkeypatch):
    set_phone(registered, debt["customer_id"])
    monkeypatch.setenv("SMS_PROVIDER", "twilio")
    monkeypatch.setenv("TWILIO_ACCOUNT_SID", "AC123")
    monkeypatch.setenv("TWILIO_AUTH_TOKEN", "twilio-secret")
    monkeypatch.setenv("TWILIO_MESSAGING_SERVICE_SID", "MG456")
    captured: dict = {}

    def urlopen(request, timeout=0):
        captured["url"] = request.full_url
        captured["headers"] = dict(request.header_items())
        captured["body"] = request.data.decode()
        return FakeResponse({"sid": "SM789", "status": "queued"})

    monkeypatch.setattr(reminders.urllib.request, "urlopen", urlopen)

    entity = debt["path"].split("/")[-1]
    row = send_reminder(registered, "OVERDUE_DEBT", entity).json()
    assert row["status"] == "SENT"
    assert row["provider_ref"] == "SM789"
    assert captured["url"].endswith("/Accounts/AC123/Messages.json")
    assert captured["headers"]["Authorization"].startswith("Basic ")
    assert "To=%2B254712345678" in captured["body"]
    assert "MessagingServiceSid=MG456" in captured["body"]
    assert "friendly+reminder" in captured["body"]
    assert registered.get(REMINDERS + "/status").json()["sms"] is True


def test_reminder_twilio_failure_and_configuration(registered, debt, monkeypatch):
    set_phone(registered, debt["customer_id"])
    monkeypatch.setenv("SMS_PROVIDER", "twilio")
    monkeypatch.setenv("TWILIO_ACCOUNT_SID", "AC123")
    monkeypatch.setenv("TWILIO_AUTH_TOKEN", "twilio-secret")
    monkeypatch.setenv("TWILIO_FROM", "+15550001111")
    monkeypatch.delenv("TWILIO_MESSAGING_SERVICE_SID", raising=False)

    cfg = reminders._provider_config()
    assert reminders._channel_configured(cfg, "SMS") is True

    monkeypatch.setattr(
        reminders.urllib.request,
        "urlopen",
        lambda *a, **k: FakeResponse(
            {
                "sid": "SM999",
                "status": "failed",
                "error_message": "Invalid 'To' number",
            }
        ),
    )
    entity = debt["path"].split("/")[-1]
    row = send_reminder(registered, "OVERDUE_DEBT", entity).json()
    assert row["status"] == "FAILED"
    assert "Invalid" in row["error"]

    monkeypatch.setenv("SMS_PROVIDER", "twilio")
    monkeypatch.delenv("TWILIO_FROM", raising=False)
    assert (
        reminders._channel_configured(reminders._provider_config(), "SMS")
        is False
    )


def test_reminder_rejects_paid_debt(registered, debt, monkeypatch):
    set_phone(registered, debt["customer_id"])
    monkeypatch.setenv("SMS_PROVIDER", "none")
    paid = registered.post(
        debt["path"] + "/payments",
        json=dict(amount="5000.00", method="CASH"),
        headers={"Idempotency-Key": str(uuid4())},
    )
    assert paid.status_code == 201
    entity = debt["path"].split("/")[-1]
    assert send_reminder(registered, "OVERDUE_DEBT", entity).status_code == 422


def test_borrowing_reminder(registered, monkeypatch):
    customer = registered.post(
        "/api/v1/customers", json=dict(name="Mwikali", phone="0722333444")
    ).json()
    item = registered.post(
        "/api/v1/items-for-lending", json=dict(name="Crates", total=10)
    ).json()
    loan = registered.post(
        "/api/v1/borrowings",
        json=dict(
            item_id=item["id"],
            customer_id=customer["id"],
            quantity=3,
            borrowed_on=str(today_nairobi()),
            due_date=str(today_nairobi()),
        ),
        headers={"Idempotency-Key": str(uuid4())},
    )
    assert loan.status_code == 201, loan.text
    monkeypatch.setenv("SMS_PROVIDER", "none")
    row = send_reminder(
        registered, "OVERDUE_BORROWING", loan.json()["id"]
    ).json()
    assert row["status"] == "SKIPPED_UNCONFIGURED"
    assert "3 x Crates" in row["message"]


def test_reminders_are_manager_only_and_business_scoped(
    registered, debt, db, data
):
    set_phone(registered, debt["customer_id"])
    change = Member.__table__.update().where(
        Member.user_id
        == select(User.id).filter_by(email=data["email"]).scalar_subquery()
    )
    db.execute(change.values(role="Cashier"))
    entity = debt["path"].split("/")[-1]
    assert registered.get(REMINDERS).status_code == 403
    assert send_reminder(registered, "OVERDUE_DEBT", entity).status_code == 403

    db.execute(change.values(role="Storekeeper"))
    assert registered.get(REMINDERS + "/status").status_code == 403

    db.execute(change.values(role="Manager"))
    other = TestClient(app, base_url="https://testserver")
    other.post(
        "/api/v1/auth/register", json={**data, "email": f"{uuid4()}@example.com"}
    )
    assert send_reminder(other, "OVERDUE_DEBT", entity).status_code == 404
