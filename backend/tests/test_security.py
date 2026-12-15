from uuid import uuid4

from fastapi.testclient import TestClient
from sqlalchemy import select, update

from app.main import app
from app.models import Member, User

AUDIT = "/api/v1/audit-logs"
PRODUCTS = "/api/v1/products"


def test_security_headers_and_health(client):
    res = client.get("/api/v1/health")
    assert res.status_code == 200
    assert res.json() == {"status": "ok"}
    assert res.headers["x-content-type-options"] == "nosniff"
    assert res.headers["x-frame-options"] == "DENY"
    assert res.headers["referrer-policy"] == "same-origin"
    assert "camera=()" in res.headers["permissions-policy"]
    assert res.headers["cache-control"] == "no-store"
    assert "strict-transport-security" in res.headers


def test_audit_logs_and_rbac_isolation(registered, data, db):
    p = registered.post(
        PRODUCTS,
        json=dict(
            name="Sugar",
            category="Food",
            unit="kg",
            price="180.00",
            cost="140.00",
            quantity="50",
            threshold="5",
        ),
    ).json()
    assert (
        registered.put(
            f"{PRODUCTS}/{p['id']}",
            json=dict(
                name="Sugar",
                category="Food",
                price="200.00",
                cost="140.00",
                threshold="5",
            ),
        ).status_code
        == 200
    )
    assert (
        registered.post(
            "/api/v1/inventory/receipts",
            json=dict(product_id=p["id"], quantity="5", unit="kg"),
        ).status_code
        == 200
    )
    assert (
        registered.post(
            "/api/v1/inventory/adjustments",
            json=dict(
                product_id=p["id"], quantity="-1", unit="kg", reason="Damaged pack"
            ),
        ).status_code
        == 200
    )
    customer = registered.post("/api/v1/customers", json=dict(name="John")).json()
    sale = registered.post(
        "/api/v1/sales",
        json=dict(
            sale_type="CREDIT",
            customer_id=customer["id"],
            discount="10.00",
            items=[dict(product_id=p["id"], quantity="2", unit="kg")],
        ),
        headers={"Idempotency-Key": str(uuid4())},
    )
    assert sale.status_code == 201, sale.text
    debt_id = registered.get("/api/v1/debts").json()[0]["id"]
    assert (
        registered.post(
            f"/api/v1/debts/{debt_id}/payments",
            json=dict(amount="100.00", method="MPESA", reference="ABC123"),
            headers={"Idempotency-Key": str(uuid4())},
        ).status_code
        == 201
    )

    actions = [row["action"] for row in registered.get(AUDIT).json()]
    for expected in (
        "business.created",
        "product.price_changed:",
        "stock.receipt:",
        "stock.adjustment:",
        "sale.recorded:",
        "sale.discount:",
        "payment.recorded:",
    ):
        assert any(a.startswith(expected) for a in actions), (expected, actions)

    filtered = registered.get(AUDIT, params=dict(prefix="product.price_changed:")).json()
    assert len(filtered) == 1
    assert filtered[0]["action"].endswith(":180.00:200.00")

    other = TestClient(app, base_url="https://testserver")
    other.post(
        "/api/v1/auth/register", json={**data, "email": f"{uuid4()}@example.com"}
    )
    other_actions = [row["action"] for row in other.get(AUDIT).json()]
    assert not any(a.startswith("product.price_changed:") for a in other_actions)

    user_id = db.scalar(select(User.id).where(User.email == data["email"]))
    for role in ("Cashier", "Storekeeper"):
        db.execute(update(Member).where(Member.user_id == user_id).values(role=role))
        assert registered.get(AUDIT).status_code == 403


def test_write_rate_limit(registered, monkeypatch):
    class FrozenClock:
        @staticmethod
        def time():
            return 1_800_000_000

    # Keep all 121 requests inside one calendar minute so the assertion is
    # deterministic even when the suite happens to cross a minute boundary.
    monkeypatch.setattr("app.dependencies.time", FrozenClock)
    statuses = [
        registered.post("/api/v1/notifications/refresh").status_code
        for _ in range(121)
    ]
    assert statuses[-1] == 429
