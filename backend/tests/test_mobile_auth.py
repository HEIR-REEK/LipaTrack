"""Bearer-token authentication used by the Flutter mobile client."""

from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

from app.main import app

AUTH = "/api/v1/auth"
TOKEN = AUTH + "/token"
REFRESH = TOKEN + "/refresh"
LOGOUT = TOKEN + "/logout"
CHANGE = TOKEN + "/change-password"


def bearer(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def token_register(client, data):
    res = client.post(TOKEN + "/register", json=data)
    assert res.status_code == 201, res.text
    return res.json()


def token_login(client, email, password):
    res = client.post(TOKEN, json={"email": email, "password": password})
    assert res.status_code == 200, res.text
    return res.json()


def test_token_register_and_bearer_access(client, data):
    tokens = token_register(client, data)
    assert tokens["token_type"] == "Bearer"
    assert tokens["expires_in"] == 900
    assert tokens["access_token"] != tokens["refresh_token"]
    assert "access" not in client.cookies

    account = client.get("/api/v1/businesses", headers=bearer(tokens["access_token"]))
    assert account.status_code == 200, account.text
    assert account.json()["role"] == "Owner"
    assert account.json()["current"]["name"] == "Shop"

    product = client.post(
        "/api/v1/products",
        headers=bearer(tokens["access_token"]),
        json=dict(
            name="Sugar",
            category="Food",
            unit="kg",
            price="180.00",
            cost="140.00",
            quantity="10",
            threshold="2",
        ),
    )
    assert product.status_code == 201, product.text


def test_token_login_refresh_rotation(client, data):
    token_register(client, data)
    first = token_login(client, data["email"], data["password"])

    refreshed = client.post(
        REFRESH, json={"refresh_token": first["refresh_token"]}
    )
    assert refreshed.status_code == 200, refreshed.text
    second = refreshed.json()
    assert second["access_token"] != first["access_token"]
    assert second["refresh_token"] != first["refresh_token"]

    assert (
        client.get("/api/v1/businesses", headers=bearer(first["access_token"]))
        .status_code
        == 401
    )
    assert (
        client.get("/api/v1/businesses", headers=bearer(second["access_token"]))
        .status_code
        == 200
    )

    # Refresh tokens rotate; a replay fails.
    assert (
        client.post(REFRESH, json={"refresh_token": first["refresh_token"]})
        .status_code
        == 401
    )
    # A refresh token is not accepted as an access token.
    assert (
        client.get("/api/v1/businesses", headers=bearer(first["refresh_token"]))
        .status_code
        == 401
    )


def test_token_logout_is_idempotent(client, data):
    tokens = token_register(client, data)
    assert (
        client.post(LOGOUT, json={"refresh_token": tokens["refresh_token"]})
        .status_code
        == 200
    )
    assert (
        client.get("/api/v1/businesses", headers=bearer(tokens["access_token"]))
        .status_code
        == 401
    )
    # Repeating logout or presenting a rotated token still returns success.
    assert (
        client.post(LOGOUT, json={"refresh_token": tokens["refresh_token"]})
        .status_code
        == 200
    )


def test_token_change_password_rotates_tokens(client, data):
    first = token_register(client, data)

    wrong = client.post(
        CHANGE,
        headers=bearer(first["access_token"]),
        json={
            "current_password": "wrongpass",
            "new_password": "NewPass123",
        },
    )
    assert wrong.status_code == 400

    same = client.post(
        CHANGE,
        headers=bearer(first["access_token"]),
        json={
            "current_password": data["password"],
            "new_password": data["password"],
        },
    )
    assert same.status_code == 422

    changed = client.post(
        CHANGE,
        headers=bearer(first["access_token"]),
        json={
            "current_password": data["password"],
            "new_password": "NewPass123",
        },
    )
    assert changed.status_code == 200, changed.text
    second = changed.json()
    assert second["access_token"] != first["access_token"]

    assert (
        client.get("/api/v1/businesses", headers=bearer(first["access_token"]))
        .status_code
        == 401
    )
    assert (
        client.get("/api/v1/businesses", headers=bearer(second["access_token"]))
        .status_code
        == 200
    )

    assert (
        client.post(
            TOKEN, json={"email": data["email"], "password": data["password"]}
        ).status_code
        == 401
    )
    assert (
        client.post(
            TOKEN, json={"email": data["email"], "password": "NewPass123"}
        ).status_code
        == 200
    )


def test_token_login_rejects_bad_credentials(client, data):
    token_register(client, data)
    assert (
        client.post(
            TOKEN, json={"email": data["email"], "password": "wrongpass"}
        ).status_code
        == 401
    )
    assert (
        client.post(
            TOKEN, json={"email": f"{uuid4()}@example.com", "password": "testpass1"}
        ).status_code
        == 401
    )


def test_token_register_rejects_duplicate_email(client, data):
    token_register(client, data)
    duplicate = client.post(TOKEN + "/register", json=data)
    assert duplicate.status_code == 409


def test_password_reset_invalidates_mobile_tokens(client, data, monkeypatch):
    sent: list[dict] = []
    monkeypatch.setattr(
        "app.accounts.send_password_reset",
        lambda to, token, minutes=30: sent.append(dict(token=token)) or (True, None),
    )
    tokens = token_register(client, data)
    assert (
        client.post(AUTH + "/forgot-password", json={"email": data["email"]})
        .status_code
        == 202
    )
    reset = client.post(
        AUTH + "/reset-password",
        json={"token": sent[0]["token"], "password": "NewPass123"},
    )
    assert reset.status_code == 200, reset.text
    assert (
        client.get("/api/v1/businesses", headers=bearer(tokens["access_token"]))
        .status_code
        == 401
    )


def test_cookie_login_still_works(registered):
    # The web client keeps using HttpOnly cookies.
    assert registered.get("/api/v1/businesses").status_code == 200
    assert registered.cookies.get("access")
