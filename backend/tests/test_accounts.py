from uuid import uuid4
from fastapi.testclient import TestClient
from app.main import app, database, engine, Session


def test_accounts():
    with engine.connect() as conn:
        tx = conn.begin()

        def fixture():
            with Session(conn, join_transaction_mode="create_savepoint") as db:
                yield db

        app.dependency_overrides[database] = fixture
        try:
            a, b = [TestClient(app, base_url="https://testserver") for _ in range(2)]
            path = "/api/v1/businesses"
            assert a.get(path).status_code == 401
            for client in (a, b):
                credentials = dict(email=f"{uuid4()}@example.com", password="testpass1")
                payload = dict(
                    **credentials,
                    owner="Jane",
                    business=dict(
                        name="Shop",
                        location="Nyeri",
                        category="Retail",
                        contact="0700000000",
                    ),
                )
                assert (
                    client.post("/api/v1/auth/register", json=payload).status_code
                    == 201
                )
                assert client.get(path).json()["role"] == "Owner"
            assert len(a.get(path).json()["businesses"]) == 1
            assert (
                a.get(
                    path, headers={"X-Business-ID": b.get(path).json()["current"]["id"]}
                ).status_code
                == 403
            )
            assert b.post("/api/v1/auth/logout").is_success
            assert b.get(path).status_code == 401
            assert (
                b.post(
                    "/api/v1/auth/login", json={**credentials, "password": "incorrect"}
                ).status_code
                == 401
            )
            assert b.post("/api/v1/auth/login", json=credentials).is_success
            assert b.post("/api/v1/auth/refresh").is_success
        finally:
            app.dependency_overrides.clear()
            tx.rollback()
