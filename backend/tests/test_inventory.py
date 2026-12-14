from uuid import uuid4, UUID
from decimal import Decimal
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select
from app.main import app
from app.models import Price, Movement, Purchase, Member, User

P = "/api/v1/products"
I = "/api/v1/inventory"
U = "/api/v1/units"
SUGAR = dict(
    name="Sugar",
    category="Food",
    cost="140",
    price="180",
    threshold="5",
    unit="kg",
    quantity="50",
)


@pytest.fixture
def pid(registered):
    res = registered.post(P, json=SUGAR)
    assert res.status_code == 201, res.text
    return res.json()["id"]


def test_stock(registered, pid, db):
    r = registered.get(I).json()
    assert len(r["units"]) == 12
    assert r["products"][0]["price"] == "180.00"
    assert Decimal(r["products"][0]["quantity"]) == 50
    assert registered.post(
        I + "/receipts", json=dict(product_id=pid, quantity="1500", unit="g")
    ).is_success
    assert registered.post(
        I + "/adjustments", json=dict(product_id=pid, quantity="-47", reason="Damaged")
    ).is_success
    p = registered.get(P).json()[0]
    assert p["low"] and Decimal(p["quantity"]) == Decimal("4.5")
    assert sorted(
        db.scalars(select(Movement.quantity).where(Movement.product_id == UUID(pid)))
    ) == [-47, Decimal("1.5"), 50]
    assert (
        db.scalar(select(Purchase.cost).where(Purchase.product_id == UUID(pid))) == 140
    )


def test_price(registered, pid, db):
    data = {k: v for k, v in SUGAR.items() if k not in ["unit", "quantity"]}
    data["price"] = "190.05"
    for _ in range(2):
        assert registered.put(P + "/" + pid, json=data).is_success
    assert sorted(
        db.scalars(select(Price.price).where(Price.product_id == UUID(pid)))
    ) == [180, Decimal("190.05")]


def test_custom(registered, pid):
    assert (
        registered.post(U, json=dict(name="sack", base="kg", factor="25")).status_code
        == 201
    )
    assert registered.post(
        I + "/receipts", json=dict(product_id=pid, quantity="2", unit="sack")
    ).is_success
    assert Decimal(registered.get(P).json()[0]["quantity"]) == 100


@pytest.mark.parametrize(
    "unit,q", [("piece", "1.5"), ("kg", "-1"), ("unknown", "2"), ("kg", "0.0000001")]
)
def test_invalid_product(registered, unit, q):
    assert (
        registered.post(P, json={**SUGAR, "unit": unit, "quantity": q}).status_code
        == 422
    )
    assert registered.get(P).json() == []


@pytest.mark.parametrize(
    "path,q,unit",
    [
        ("receipts", "0", "kg"),
        ("receipts", "-1", "kg"),
        ("receipts", "2", "L"),
        ("adjustments", "-51", "kg"),
        ("adjustments", "0", "kg"),
    ],
)
def test_invalid_change(registered, pid, path, q, unit):
    assert (
        registered.post(
            I + "/" + path,
            json=dict(product_id=pid, quantity=q, unit=unit, reason="Count"),
        ).status_code
        == 422
    )
    assert Decimal(registered.get(P).json()[0]["quantity"]) == 50


def test_isolation(registered, pid, data):
    other = TestClient(app, base_url="https://testserver")
    other.post(
        "/api/v1/auth/register", json={**data, "email": f"{uuid4()}@example.com"}
    )
    assert other.get(P).json() == []
    assert (
        other.post(I + "/receipts", json=dict(product_id=pid, quantity=1)).status_code
        == 404
    )


@pytest.mark.parametrize("role", ["Manager", "Storekeeper", "Cashier"])
def test_roles(registered, role, db, data, pid):
    db.execute(
        Member.__table__.update()
        .where(
            Member.user_id
            == select(User.id).filter_by(email=data["email"]).scalar_subquery()
        )
        .values(role=role)
    )
    assert registered.get(I).is_success
    assert registered.post(P, json=SUGAR).status_code == (
        403 if role == "Cashier" else 201
    )
    if role == "Cashier":
        for path in ["receipts", "adjustments"]:
            assert (
                registered.post(
                    I + "/" + path,
                    json=dict(product_id=pid, quantity=1, reason="count"),
                ).status_code
                == 403
            )
