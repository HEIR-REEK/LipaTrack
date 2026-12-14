from uuid import uuid4
import pytest
from fastapi.testclient import TestClient
from app.main import app
from app.dependencies import database, engine, Session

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
