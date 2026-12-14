from uuid import uuid4, UUID
from decimal import Decimal
import pytest
from sqlalchemy import select
from fastapi.testclient import TestClient
from app.main import app
from app.models import Debt, Movement, Member, User

S = "/api/v1/sales"
P = "/api/v1/products"
C = "/api/v1/customers"


def product(client, name="Sugar", price=180, unit="kg", q="1.5"):
    r = client.post(
        P,
        json=dict(
            name=name,
            price=price,
            unit=unit,
            cost=1,
            category="Shop",
            quantity=50,
            threshold=5,
        ),
    )
    return dict(product_id=r.json()["id"], quantity=q, unit=unit)


def sell(client, lines, key=None, **kw):
    return client.post(
        S,
        json={"sale_type": "CASH", "items": lines, **kw},
        headers={"Idempotency-Key": key or str(uuid4())},
    )


def test_cash(registered, db):
    line = product(registered)
    result = sell(registered, [dict(**line, unit_price="1", line_total=0)], total=1)
    assert result.status_code == 201, result.text
    sale = result.json()
    assert sale["total"] == "270.00"
    assert Decimal(registered.get(P).json()[0]["quantity"]) == Decimal("48.5")
    assert db.scalar(select(Debt).where(Debt.sale_id == UUID(sale["id"]))) is None
    assert db.scalar(
        select(Movement.quantity).where(Movement.reason == sale["id"])
    ) == Decimal("-1.5")
    registered.put(
        P + "/" + line["product_id"],
        json=dict(name="Brown", price=200, cost=1, category="Shop", threshold=2),
    )
    assert registered.get(S + "/" + sale["id"]).json() == sale


def test_four(registered):
    lines = [
        product(registered),
        product(registered, "Rice", 200, "kg", 2),
        product(registered, "Oil", 250, "L", "0.5"),
        product(registered, "Soap", 150, "piece", 2),
    ]
    assert sell(registered, lines).json()["total"] == "1095.00"


def test_credit(registered, db):
    c = registered.post(C, json={"name": "John"}).json()["id"]
    line = product(registered, "Rice", 200, "kg", 25)
    assert sell(registered, [line], sale_type="CREDIT").status_code == 422
    sale = sell(registered, [line], sale_type="CREDIT", customer_id=c).json()
    debt = db.execute(
        select(Debt.original_amount, Debt.status, Debt.customer_id).where(
            Debt.sale_id == UUID(sale["id"])
        )
    ).one()
    assert tuple(debt) == (5000, "UNPAID", UUID(c))
    assert registered.put(C + "/" + c, json={"name": "John Doe"}).is_success
    assert registered.get(C + "/" + c).json()["name"] == "John Doe"
    assert (
        registered.get(S, params={"customer_id": c}).json()[0]["customer_name"]
        == "John"
    )


def test_retry(registered):
    line = product(registered)
    first = sell(registered, [line], "retry")
    second = sell(registered, [line], "retry")
    assert first.json() == second.json() and first.status_code == 201
    assert sell(registered, [dict(line, quantity=3)], "retry").status_code == 409
    assert len(registered.get(S).json()) == 1
    assert Decimal(registered.get(P).json()[0]["quantity"]) == Decimal("48.5")


def test_midway(registered, db):
    line = product(registered, q=30)
    assert sell(registered, [line, line]).status_code == 422
    assert Decimal(registered.get(P).json()[0]["quantity"]) == 50
    assert registered.get(S).json() == []
    assert (
        db.scalar(
            select(Movement.id).filter_by(
                product_id=UUID(line["product_id"]), kind="sale"
            )
        )
        is None
    )


@pytest.mark.parametrize("quantity", [0, -1, "1.5", 51])
def test_invalid(registered, quantity):
    assert (
        sell(registered, [product(registered, unit="piece", q=quantity)]).status_code
        == 422
    )


def test_conversion(registered):
    line = product(registered, q=1500)
    line["unit"] = "g"
    assert sell(registered, [line], discount="10.25").json()["total"] == "259.75"
    assert sell(registered, [dict(line, unit="L")]).status_code == 422
    assert sell(registered, [dict(line, expected_price=160)]).status_code == 409


def test_scope(registered, data):
    other = TestClient(app, base_url="https://testserver")
    other.post(
        "/api/v1/auth/register", json={**data, "email": f"{uuid4()}@example.com"}
    )
    line = product(registered)
    cid = registered.post(C, json={"name": "Jane"}).json()["id"]
    sid = sell(registered, [line]).json()["id"]
    assert other.get(S).json() == other.get(C).json() == []
    assert (
        other.get(S + "/" + sid).status_code
        == other.get(C + "/" + cid).status_code
        == 404
    )
    assert sell(other, [line]).status_code == 404
    assert sell(other, [product(other)], customer_id=cid).status_code == 404


def test_roles(registered, data, db):
    line = product(registered)
    change = Member.__table__.update().where(
        Member.user_id
        == select(User.id).filter_by(email=data["email"]).scalar_subquery()
    )
    db.execute(change.values(role="Cashier"))
    assert sell(registered, [line], discount=1).status_code == 403
    assert sell(registered, [line]).is_success
    db.execute(change.values(role="Storekeeper"))
    assert sell(registered, [line]).status_code == 403
    assert registered.get(C).status_code == 403
