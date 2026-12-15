from datetime import datetime, timedelta
from uuid import UUID, uuid4

from fastapi.testclient import TestClient
from sqlalchemy import select, update

from app.main import app
from app.models import Debt, Member, User
from app.notifications_worker import NAIROBI, today_nairobi

SALES = "/api/v1/sales"
DEBTS = "/api/v1/debts"
REPORTS = "/api/v1/reports"
NOTIFS = "/api/v1/notifications"


def seed_activity(client):
    sugar = client.post(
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
    soap = client.post(
        "/api/v1/products",
        json=dict(
            name="Soap",
            category="Home",
            unit="piece",
            price="50.00",
            cost="30.00",
            quantity="5",
            threshold="5",
        ),
    ).json()
    customer = client.post("/api/v1/customers", json=dict(name="John")).json()

    cash_sale = client.post(
        SALES,
        json=dict(
            sale_type="CASH",
            items=[dict(product_id=sugar["id"], quantity="1.5", unit="kg")],
        ),
        headers={"Idempotency-Key": str(uuid4())},
    )
    assert cash_sale.status_code == 201, cash_sale.text

    credit_sale = client.post(
        SALES,
        json=dict(
            sale_type="CREDIT",
            customer_id=customer["id"],
            items=[dict(product_id=sugar["id"], quantity="20", unit="kg")],
        ),
        headers={"Idempotency-Key": str(uuid4())},
    )
    assert credit_sale.status_code == 201, credit_sale.text

    debt_id = client.get(DEBTS).json()[0]["id"]
    repay = client.post(
        f"{DEBTS}/{debt_id}/payments",
        json=dict(amount="1500.00", method="CASH"),
        headers={"Idempotency-Key": str(uuid4())},
    )
    assert repay.status_code == 201, repay.text

    item = client.post(
        "/api/v1/items-for-lending", json=dict(name="Crates", total=10)
    ).json()
    yesterday = str(today_nairobi() - timedelta(days=1))
    loan = client.post(
        "/api/v1/borrowings",
        json=dict(
            item_id=item["id"],
            customer_id=customer["id"],
            quantity=5,
            borrowed_on=yesterday,
            due_date=yesterday,
        ),
        headers={"Idempotency-Key": str(uuid4())},
    )
    assert loan.status_code == 201, loan.text
    return dict(sugar=sugar, soap=soap, customer=customer, debt_id=debt_id)


def test_dashboard_and_report_totals(registered):
    seed_activity(registered)
    today = today_nairobi().isoformat()

    dash = registered.get("/api/v1/dashboard")
    assert dash.status_code == 200, dash.text
    d = dash.json()
    assert d["sales_today"] == dict(
        count=2, total="3870.00", cash="270.00", credit="3600.00"
    )
    assert d["outstanding_debts"] == dict(
        total="2100.00", count=1, overdue_count=0
    )
    assert d["total_customers"] == 1
    assert d["low_stock_count"] == 1
    assert d["low_stock_products"][0]["name"] == "Soap"
    assert d["overdue_borrowings_count"] == 1
    assert len(d["recent_transactions"]) == 2
    assert d["unread_notifications"] >= 1

    for period in ("daily", "weekly", "monthly"):
        res = registered.get(
            f"{REPORTS}/sales", params=dict(period=period, start=today, end=today)
        )
        assert res.status_code == 200, res.text
        body = res.json()
        assert body["totals"] == dict(
            sales_count=2,
            total="3870.00",
            cash="270.00",
            credit="3600.00",
            discount="0.00",
        )
        assert len(body["buckets"]) == 1

    debts = registered.get(f"{REPORTS}/debts").json()
    assert debts["totals"] == dict(
        count=1,
        original_amount="3600.00",
        amount_paid="1500.00",
        outstanding="2100.00",
        overdue_count=0,
        overdue_amount="0.00",
    )

    inv = registered.get(f"{REPORTS}/inventory").json()
    assert inv["totals"] == dict(
        product_count=2,
        low_stock_count=1,
        cost_value="4140.00",
        retail_value="5380.00",
    )
    low_only = registered.get(
        f"{REPORTS}/inventory", params=dict(low_stock_only="true")
    ).json()
    assert [p["name"] for p in low_only["products"]] == ["Soap"]

    borrowings = registered.get(f"{REPORTS}/borrowings").json()
    assert borrowings["totals"] == dict(
        active_loans=1,
        overdue_loans=1,
        total_outstanding_units=5,
        overdue_units=5,
    )

    repayments = registered.get(
        f"{REPORTS}/repayments", params=dict(start=today, end=today)
    ).json()
    assert repayments["totals"] == dict(
        count=1, total="1500.00", cash="1500.00", mpesa="0.00"
    )
    assert repayments["repayments"][0]["verification"] == "MANUAL"


def test_notifications_overdue_dedupe_and_read(registered, db):
    seeded = seed_activity(registered)
    old_date = datetime.now(NAIROBI) - timedelta(days=35)
    db.execute(
        update(Debt)
        .where(Debt.id == UUID(seeded["debt_id"]))
        .values(created_at=old_date)
    )

    first = registered.post(f"{NOTIFS}/refresh")
    assert first.status_code == 200, first.text
    assert first.json() == dict(
        low_stock=1,
        overdue_debts=1,
        overdue_borrowings=1,
        daily_summary=1,
        total=4,
    )

    second = registered.post(f"{NOTIFS}/refresh")
    assert second.status_code == 200
    assert second.json()["total"] == 0

    listed = registered.get(NOTIFS).json()
    kinds = {n["kind"] for n in listed["notifications"]}
    assert kinds == {
        "LOW_STOCK",
        "OVERDUE_DEBT",
        "OVERDUE_BORROWING",
        "NEW_REPAYMENT",
        "DAILY_SUMMARY",
    }
    assert listed["unread_count"] == 5

    nid = listed["notifications"][0]["id"]
    assert registered.post(f"{NOTIFS}/{nid}/read").status_code == 200
    after = registered.get(NOTIFS).json()
    assert after["unread_count"] == 4
    assert len(after["notifications"]) == 5

    unread_only = registered.get(NOTIFS, params=dict(unread_only="true")).json()
    assert len(unread_only["notifications"]) == 4

    assert registered.post(f"{NOTIFS}/read-all").json() == {"updated": 4}
    assert registered.get(NOTIFS).json()["unread_count"] == 0


def test_invalid_date_range(registered):
    today = today_nairobi()
    yesterday = today - timedelta(days=1)
    assert (
        registered.get(
            f"{REPORTS}/sales",
            params=dict(start=today.isoformat(), end=yesterday.isoformat()),
        ).status_code
        == 422
    )
    assert (
        registered.get(
            f"{REPORTS}/repayments",
            params=dict(start=today.isoformat(), end=yesterday.isoformat()),
        ).status_code
        == 422
    )


def test_roles_and_isolation(registered, data, db):
    seed_activity(registered)
    registered.post(f"{NOTIFS}/refresh")
    nid = registered.get(NOTIFS).json()["notifications"][0]["id"]

    # Another business cannot see or mutate records.
    other = TestClient(app, base_url="https://testserver")
    other.post(
        "/api/v1/auth/register", json={**data, "email": f"{uuid4()}@example.com"}
    )
    assert other.get("/api/v1/dashboard").json()["total_customers"] == 0
    assert other.get(f"{REPORTS}/sales").json()["totals"]["sales_count"] == 0
    assert other.get(f"{REPORTS}/debts").json()["debts"] == []
    assert other.get(f"{REPORTS}/inventory").json()["products"] == []
    assert other.get(f"{REPORTS}/borrowings").json()["borrowings"] == []
    assert other.get(f"{REPORTS}/repayments").json()["repayments"] == []
    assert other.get(NOTIFS).json()["notifications"] == []
    assert other.post(f"{NOTIFS}/{nid}/read").status_code == 404

    # Cashier role restrictions.
    user_id = db.scalar(select(User.id).where(User.email == data["email"]))
    db.execute(update(Member).where(Member.user_id == user_id).values(role="Cashier"))
    for path in ("sales", "debts", "inventory", "borrowings", "repayments"):
        assert registered.get(f"{REPORTS}/{path}").status_code == 403
    cashier_kinds = {n["kind"] for n in registered.get(NOTIFS).json()["notifications"]}
    assert "LOW_STOCK" not in cashier_kinds
    assert "DAILY_SUMMARY" not in cashier_kinds
    assert "sales_today" in registered.get("/api/v1/dashboard").json()

    # Storekeeper role restrictions.
    db.execute(
        update(Member).where(Member.user_id == user_id).values(role="Storekeeper")
    )
    assert registered.get(f"{REPORTS}/inventory").status_code == 200
    for path in ("sales", "debts", "borrowings", "repayments"):
        assert registered.get(f"{REPORTS}/{path}").status_code == 403
    sk_kinds = {n["kind"] for n in registered.get(NOTIFS).json()["notifications"]}
    assert sk_kinds == {"LOW_STOCK"}
    sk_dash = registered.get("/api/v1/dashboard").json()
    assert sk_dash["low_stock_count"] == 1
    assert "sales_today" not in sk_dash
    assert "outstanding_debts" not in sk_dash
