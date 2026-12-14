from uuid import uuid4
import jwt, pytest
from fastapi.testclient import TestClient
from sqlalchemy import select
from app.main import app
from app import accounts
from app.models import User, Member, Business, Audit
from app.dependencies import database, engine, Session, secret

AUTH = "/api/v1/auth/"
PATH = "/api/v1/businesses"


@pytest.fixture
def db():
    with engine.connect() as conn:
        tx = conn.begin()

        def fixture():
            with Session(conn, join_transaction_mode="create_savepoint") as session:
                yield session

        app.dependency_overrides[database] = fixture
        try:
            yield conn
        finally:
            app.dependency_overrides.clear()
            tx.rollback()


@pytest.fixture
def client(db):
    return TestClient(app, base_url="https://testserver")


@pytest.fixture
def data():
    return dict(
        email=f"{uuid4()}@example.com",
        password="testpass1",
        owner="Jane",
        business=dict(
            name="Shop", location="Nyeri", category="Retail", contact="0700000000"
        ),
    )


@pytest.fixture
def registered(client, data):
    assert client.post(AUTH + "register", json=data).status_code == 201
    return client


def test_unauthorized(client):
    assert client.get(PATH).status_code == 401


def test_password_hash(db, registered, data):
    hashed = db.scalar(select(User.password_hash).where(User.email == data["email"]))
    assert hashed.startswith("$argon2id$") and accounts.hasher.verify(
        hashed, data["password"]
    )


def test_duplicate(registered, data):
    data["email"] = data["email"].upper()
    assert registered.post(AUTH + "register", json=data).status_code == 409


@pytest.mark.parametrize(
    "key,value",
    [("email", "bad"), ("password", "short"), ("owner", " "), ("name", "  ")],
)
def test_validation(client, data, key, value):
    target = data if key in data else data["business"]
    target[key] = value
    result = client.post(AUTH + "register", json=data)
    assert result.status_code == 422 and data["password"] not in result.text


def test_rollback(client, data, db, monkeypatch):
    original = accounts.create

    def failure(*args):
        original(*args)
        raise RuntimeError("business failed")

    monkeypatch.setattr(accounts, "create", failure)
    data["business"]["name"] = str(uuid4())
    with pytest.raises(RuntimeError, match="business failed"):
        client.post(AUTH + "register", json=data)
    assert db.scalar(select(User.id).where(User.email == data["email"])) is None
    assert (
        db.scalar(select(Business.id).where(Business.name == data["business"]["name"]))
        is None
    )


@pytest.mark.parametrize("role", ["Owner", "Cashier", "Manager", "Storekeeper"])
def test_permissions(registered, role, data, db):
    uid = db.scalar(select(User.id).where(User.email == data["email"]))
    db.execute(Member.__table__.update().where(Member.user_id == uid).values(role=role))
    assert registered.get(PATH).json()["role"] == role
    assert registered.post(PATH, json=data["business"]).status_code == (
        201 if role == "Owner" else 403
    )


def test_isolation(registered, data):
    other = TestClient(app, base_url="https://testserver")
    other.post(AUTH + "register", json={**data, "email": f"{uuid4()}@example.com"})
    headers = {"X-Business-ID": other.get(PATH).json()["current"]["id"]}
    assert len(registered.get(PATH).json()["businesses"]) == 1
    assert registered.get(PATH, headers=headers).status_code == 403
    assert (
        registered.post(PATH, headers=headers, json=data["business"]).status_code == 403
    )


def test_login(registered, data):
    assert (
        registered.post(
            AUTH + "login", json={**data, "password": "incorrect"}
        ).status_code
        == 401
    )
    assert registered.post(AUTH + "login", json=data).is_success


def test_logout(registered, data, db):
    token = registered.cookies["access"]
    assert registered.post(AUTH + "logout").is_success
    assert (
        registered.get(PATH, headers={"Cookie": "access=" + token}).status_code == 401
    )
    actions = db.scalars(
        select(Audit.action).join(User).where(User.email == data["email"])
    ).all()
    assert set(actions) == {"session.started", "session.ended", "business.created"}


@pytest.mark.parametrize("kind", ["expired", "malformed", "refresh"])
def test_invalid_access(registered, kind):
    claims = jwt.decode(registered.cookies["access"], secret, algorithms=["HS256"])
    token = {
        "expired": jwt.encode({**claims, "exp": 1}, secret),
        "malformed": "bad",
        "refresh": registered.cookies["refresh"],
    }[kind]
    assert (
        registered.get(PATH, headers={"Cookie": "access=" + token}).status_code == 401
    )


def test_rotation(registered):
    token = registered.cookies["refresh"]
    assert registered.post(AUTH + "refresh").is_success
    assert (
        registered.post(
            AUTH + "refresh", headers={"Cookie": "refresh=" + token}
        ).status_code
        == 401
    )
    assert registered.get(PATH).is_success


def test_limit(client, monkeypatch):
    from app import dependencies
    from types import SimpleNamespace

    monkeypatch.setattr(dependencies, "time", SimpleNamespace(time=lambda: 1800))
    for _ in range(30):
        assert client.post(AUTH + "refresh").status_code == 401
    assert client.post(AUTH + "refresh").status_code == 429
