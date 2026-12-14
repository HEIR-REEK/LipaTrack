from uuid import uuid4
from datetime import timedelta
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select
from app.main import app
from app.lending import today
from app.models import Member, User

I = "/api/v1/items-for-lending"
B = "/api/v1/borrowings"


@pytest.fixture
def loan(registered):
    c = registered.post("/api/v1/customers", json={"name": "John"}).json()
    i = registered.post(I, json={"name": "Crates", "total": 20}).json()
    return dict(customer_id=c["id"], item_id=i["id"], quantity=5, due_date=str(today()))


def available(client):
    return client.get(I).json()[0]["available"]


def test_returns(registered, loan):
    a = registered
    key = {"Idempotency-Key": str(uuid4())}
    r = a.post(B, json=loan, headers=key)
    assert r.status_code == 201, r.text
    assert a.post(B, json=loan, headers=key).json() == r.json()
    path = B + "/" + r.json()["id"] + "/returns"
    assert available(a) == 15 and a.get(B).json()[0]["status"] == "OUT"
    for condition, n, stock, remaining in [
        ("GOOD", 2, 17, 3),
        ("DAMAGED", 1, 17, 2),
        ("MISSING", 1, 17, 1),
        ("GOOD", 1, 18, 0),
    ]:
        key = {"Idempotency-Key": str(uuid4())}
        body = dict(quantity=n, condition=condition)
        for _ in range(2):
            assert a.post(path, json=body, headers=key).status_code == 201
        d = a.get(B).json()[0]
        assert d["outstanding"] == remaining and available(a) == stock
        assert d["status"] == ("PARTIALLY_RETURNED" if remaining else "RETURNED")
    assert len(d["returns"]) == 4
    assert a.post(path, json=dict(quantity=1, condition="GOOD")).status_code == 422
    assert a.get("/api/v1/debts").json() == []


def test_overdue(registered, loan):
    past = str(today() - timedelta(days=1))
    loan.update(borrowed_on=past, due_date=past)
    assert registered.post(B, json=loan).is_success
    assert registered.get(B).json()[0]["status"] == "OVERDUE"


@pytest.mark.parametrize("qty", [0, -1, 1.5, 21])
def test_invalid(registered, loan, qty):
    assert registered.post(B, json=dict(loan, quantity=qty)).status_code == 422
    assert available(registered) == 20


def test_edit(registered, loan):
    registered.post(B, json=loan)
    path = I + "/" + loan["item_id"]
    assert registered.put(path, json=dict(name="Crates", total=4)).status_code == 422
    assert registered.put(path, json=dict(name="Boxes", total=25)).is_success
    assert available(registered) == 20


def test_isolation(registered, data, loan):
    other = TestClient(app, base_url="https://testserver")
    other.post(
        "/api/v1/auth/register", json={**data, "email": f"{uuid4()}@example.com"}
    )
    did = registered.post(B, json=loan).json()["id"]
    assert other.get(I).json() == other.get(B).json() == []
    assert other.post(B, json=loan).status_code == 404
    assert (
        other.post(
            B + "/" + did + "/returns", json=dict(quantity=1, condition="GOOD")
        ).status_code
        == 404
    )


def test_roles(registered, loan, data, db):
    change = Member.__table__.update().where(
        Member.user_id
        == select(User.id).filter_by(email=data["email"]).scalar_subquery()
    )
    db.execute(change.values(role="Cashier"))
    assert registered.post(I, json=dict(name="Chairs", total=10)).status_code == 403
    assert registered.post(B, json=loan).is_success
    db.execute(change.values(role="Storekeeper"))
    assert registered.get(B).status_code == 403
