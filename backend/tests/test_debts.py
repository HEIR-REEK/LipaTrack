from uuid import uuid4
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select
from app.main import app
from app.models import Member, User, Audit

ROOT = "/api/v1/debts"


@pytest.fixture
def debt(registered):
    c = registered.post("/api/v1/customers", json={"name": "John"}).json()
    p = registered.post(
        "/api/v1/products",
        json=dict(
            name="Rice",
            category="Shop",
            price=200,
            cost=140,
            threshold=1,
            quantity=50,
            unit="kg",
        ),
    ).json()
    sale = registered.post(
        "/api/v1/sales",
        headers={"Idempotency-Key": str(uuid4())},
        json=dict(
            customer_id=c["id"],
            sale_type="CREDIT",
            items=[dict(product_id=p["id"], quantity=25, unit="kg")],
        ),
    )
    assert sale.is_success
    d = registered.get(
        ROOT, params={"status": "UNPAID", "customer_id": c["id"]}
    ).json()[0]
    assert d["balance"] == d["original_amount"] == "5000.00"
    return ROOT + "/" + d["id"]


def pay(client, path, amount, key=None, **extra):
    return client.post(
        path + "/payments",
        json={"amount": amount, "method": "CASH", **extra},
        headers={"Idempotency-Key": key or str(uuid4())},
    )


def test_installments(registered, debt, db):
    first = pay(registered, debt, 1500, method="MPESA", reference="REF123").json()
    assert first["status"] == "PARTIALLY_PAID" and first["balance"] == "3500.00"
    assert pay(registered, debt, 2000).json()["balance"] == "1500.00"
    assert pay(registered, debt, "1500.01").status_code == 422
    last = pay(registered, debt, 1500).json()
    assert (
        last["status"] == "PAID"
        and last["balance"] == "0.00"
        and last["amount_paid"] == "5000.00"
    )
    assert registered.get(debt).json() == last
    assert registered.get(ROOT + "?status=UNPAID").json() == []
    assert registered.get(ROOT + "?status=PAID").json()[0]["balance"] == "0.00"
    assert (
        len(last["payments"]) == 3 and last["payments"][0]["verification"] == "MANUAL"
    )
    assert last["payments"][0]["reference"] == "REF123"
    assert db.scalar(
        select(Audit.id).where(
            Audit.action == "payment.recorded:" + last["payments"][0]["id"]
        )
    )
    assert pay(registered, debt, 1).status_code == 422


def test_retry(registered, debt):
    first = pay(registered, debt, "0.01", "same")
    assert first.json()["balance"] == "4999.99"
    assert pay(registered, debt, "0.01", "same").json() == first.json()
    assert pay(registered, debt, 1, "same").status_code == 409
    assert len(registered.get(debt).json()["payments"]) == 1


@pytest.mark.parametrize("amount", [0, -10, "1.001", 5001])
def test_invalid(registered, debt, amount):
    assert pay(registered, debt, amount).status_code == 422
    assert registered.get(debt).json()["payments"] == []


def test_manual_only(registered, debt):
    assert (
        pay(registered, debt, 50, verification="PROVIDER_VERIFIED").status_code == 422
    )


def test_scope(registered, debt, data):
    other = TestClient(app, base_url="https://testserver")
    other.post(
        "/api/v1/auth/register", json={**data, "email": f"{uuid4()}@example.com"}
    )
    assert other.get(ROOT).json() == []
    assert other.get(debt).status_code == pay(other, debt, 100).status_code == 404


def test_roles(registered, db, debt, data):
    change = Member.__table__.update().where(
        Member.user_id
        == select(User.id).filter_by(email=data["email"]).scalar_subquery()
    )
    db.execute(change.values(role="Storekeeper"))
    assert (
        registered.get(ROOT).status_code
        == pay(registered, debt, 100).status_code
        == 403
    )
    db.execute(change.values(role="Cashier"))
    assert pay(registered, debt, 5000).json()["status"] == "PAID"
