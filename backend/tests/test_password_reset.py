"""Password reset, change password, email delivery and DB URL handling."""

from __future__ import annotations

import hashlib
import json
from datetime import datetime, timedelta, timezone
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select, update

from app import emailer
from app.config import database_url
from app.main import app
from app.models import PasswordReset, User

AUTH = "/api/v1/auth"
FORGOT = AUTH + "/forgot-password"
RESET = AUTH + "/reset-password"
CHANGE = AUTH + "/change-password"


@pytest.fixture
def outbox(monkeypatch):
    sent: list[dict] = []

    def fake(to, token, minutes=30):
        sent.append(dict(to=to, token=token, minutes=minutes))
        return True, "test-email"

    monkeypatch.setattr("app.accounts.send_password_reset", fake)
    return sent


def waitlisted(client, email):
    return client.post(FORGOT, json={"email": email})


def reset(client, token, password):
    return client.post(RESET, json={"token": token, "password": password})


def test_forgot_password_hides_account_existence(registered, data, outbox, db):
    known = waitlisted(registered, data["email"])
    assert known.status_code == 202
    assert "If that email is registered" in known.json()["detail"]
    assert len(outbox) == 1
    assert outbox[0]["to"] == data["email"]
    assert outbox[0]["minutes"] == 30

    token = outbox[0]["token"]
    assert len(token) >= 20
    row = db.execute(
        select(PasswordReset.token_hash, PasswordReset.expires_at).where(
            PasswordReset.user_id
            == select(User.id).filter_by(email=data["email"]).scalar_subquery()
        )
    ).one()
    assert row.token_hash == hashlib.sha256(token.encode()).hexdigest()
    assert row.token_hash != token
    assert row.expires_at > datetime.now(timezone.utc)

    unknown = waitlisted(registered, f"{uuid4()}@example.com")
    assert unknown.status_code == 202
    assert unknown.json() == known.json()
    assert len(outbox) == 1


def test_forgot_password_cooldown(registered, data, outbox):
    assert waitlisted(registered, data["email"]).status_code == 202
    assert waitlisted(registered, data["email"]).status_code == 202
    assert len(outbox) == 1


def test_reset_password_invalidates_existing_sessions(
    registered, data, outbox
):
    assert waitlisted(registered, data["email"]).status_code == 202
    token = outbox[0]["token"]

    result = reset(registered, token, "NewPass123")
    assert result.status_code == 200, result.text
    assert "Sign in" in result.json()["detail"]

    # The reset response clears cookies and the stored session id is gone.
    assert registered.get("/api/v1/businesses").status_code == 401

    old_login = registered.post(
        AUTH + "/login",
        json={"email": data["email"], "password": data["password"]},
    )
    assert old_login.status_code == 401

    new_login = registered.post(
        AUTH + "/login",
        json={"email": data["email"], "password": "NewPass123"},
    )
    assert new_login.status_code == 200

    # The link is single-use.
    assert reset(registered, token, "Another123").status_code == 400


def test_reset_password_rejects_invalid_and_expired_tokens(
    registered, data, outbox, db
):
    assert reset(registered, "x" * 40, "NewPass123").status_code == 400

    assert waitlisted(registered, data["email"]).status_code == 202
    token = outbox[0]["token"]
    db.execute(
        update(PasswordReset)
        .where(
            PasswordReset.user_id
            == select(User.id).filter_by(email=data["email"]).scalar_subquery()
        )
        .values(expires_at=datetime.now(timezone.utc) - timedelta(minutes=1))
    )
    assert reset(registered, token, "NewPass123").status_code == 400

    # A used token cannot be replayed even if it has not expired.
    db.execute(
        update(PasswordReset).values(
            created_at=datetime.now(timezone.utc) - timedelta(minutes=5)
        )
    )
    assert waitlisted(registered, data["email"]).status_code == 202
    fresh = outbox[-1]["token"]
    assert reset(registered, fresh, "NewPass123").status_code == 200
    assert reset(registered, fresh, "Another123").status_code == 400


def test_change_password_requires_current_and_rotates_session(
    registered, data
):
    wrong = registered.post(
        CHANGE,
        json={"current_password": "wrongpass", "new_password": "NewPass123"},
    )
    assert wrong.status_code == 400

    same = registered.post(
        CHANGE,
        json={
            "current_password": data["password"],
            "new_password": data["password"],
        },
    )
    assert same.status_code == 422

    old_access = registered.cookies.get("access")
    changed = registered.post(
        CHANGE,
        json={
            "current_password": data["password"],
            "new_password": "NewPass123",
        },
    )
    assert changed.status_code == 200, changed.text
    assert registered.cookies.get("access") != old_access
    assert registered.get("/api/v1/businesses").status_code == 200

    assert (
        registered.post(
            AUTH + "/login",
            json={"email": data["email"], "password": data["password"]},
        ).status_code
        == 401
    )
    assert (
        registered.post(
            AUTH + "/login",
            json={"email": data["email"], "password": "NewPass123"},
        ).status_code
        == 200
    )


def test_password_endpoints_require_authentication(registered):
    anonymous = TestClient(app, base_url="https://testserver")
    assert (
        anonymous.post(
            CHANGE,
            json={
                "current_password": "testpass1",
                "new_password": "NewPass123",
            },
        ).status_code
        == 401
    )


def test_database_url_normalises_managed_provider_schemes(monkeypatch):
    monkeypatch.setenv(
        "DATABASE_URL", "postgres://user:pass@db.example:5432/shop"
    )
    assert (
        database_url()
        == "postgresql+psycopg://user:pass@db.example:5432/shop"
    )
    monkeypatch.setenv(
        "DATABASE_URL", "postgresql://user:pass@db.example/shop?sslmode=require"
    )
    assert (
        database_url()
        == "postgresql+psycopg://user:pass@db.example/shop?sslmode=require"
    )
    monkeypatch.setenv(
        "DATABASE_URL", "postgresql+psycopg://user:pass@db.example/shop"
    )
    assert database_url() == "postgresql+psycopg://user:pass@db.example/shop"


class FakeResponse:
    def __init__(self, payload):
        self.payload = payload

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def read(self):
        return json.dumps(self.payload).encode()


def test_resend_email_payload(monkeypatch):
    monkeypatch.setenv("EMAIL_PROVIDER", "resend")
    monkeypatch.setenv("RESEND_API_KEY", "re_test_key")
    monkeypatch.setenv("EMAIL_FROM", "LipaTrack <no-reply@example.test>")
    monkeypatch.setenv("FRONTEND_URL", "https://app.example.test/")
    captured = {}

    def urlopen(request, timeout=0):
        captured["url"] = request.full_url
        captured["auth"] = request.get_header("Authorization")
        captured["body"] = json.loads(request.data)
        return FakeResponse({"id": "email-123"})

    monkeypatch.setattr(emailer.urllib.request, "urlopen", urlopen)

    sent, ref = emailer.send_password_reset("owner@example.test", "tok en", 30)
    assert sent is True and ref == "email-123"
    assert captured["url"] == "https://api.resend.com/emails"
    assert captured["auth"] == "Bearer re_test_key"
    assert captured["body"]["to"] == ["owner@example.test"]
    assert captured["body"]["from"] == "LipaTrack <no-reply@example.test>"
    assert "https://app.example.test/reset-password?token=tok%20en" in (
        captured["body"]["text"]
    )
    assert "https://app.example.test/reset-password?token=tok%20en" in (
        captured["body"]["html"]
    )


def test_email_log_mode_and_missing_provider(monkeypatch, caplog):
    monkeypatch.setenv("EMAIL_PROVIDER", "log")
    assert emailer.send_password_reset("owner@example.test", "token")[0] is True
    assert "token" in caplog.text

    monkeypatch.setenv("EMAIL_PROVIDER", "none")
    sent, error = emailer.send_password_reset("owner@example.test", "token")
    assert sent is False and "not configured" in error


def test_unknown_email_does_not_audit_or_store(registered, db):
    before = db.execute(select(PasswordReset.id)).all()
    assert waitlisted(registered, f"{uuid4()}@example.com").status_code == 202
    assert db.execute(select(PasswordReset.id)).all() == before
