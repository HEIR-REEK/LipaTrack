import hmac
import time
from typing import Annotated
from uuid import UUID

import jwt
from fastapi import (
    Depends,
    Header,
    HTTPException,
    Request,
)
from sqlalchemy import case, delete, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.orm import Session

from .config import secret
from .models import AuthWindow, Business, Member, User, engine


def database():
    with Session(engine) as db:
        yield db


DB = Annotated[Session, Depends(database)]


def _hit_window(db: Session, client_ip: str, bucket: str, max_hits: int) -> None:
    minute = int(time.time() // 60)
    raw = f"{bucket}:{client_ip}".encode() if bucket else client_ip.encode()
    key = hmac.digest(secret.encode(), raw, "sha256").hex()
    db.execute(delete(AuthWindow).where(AuthWindow.minute < minute - 1))
    count = db.scalar(
        insert(AuthWindow)
        .values(client_key=key, minute=minute, hits=1)
        .on_conflict_do_update(
            index_elements=[AuthWindow.client_key],
            set_={
                "minute": minute,
                "hits": case(
                    (AuthWindow.minute == minute, AuthWindow.hits + 1), else_=1
                ),
            },
        )
        .returning(AuthWindow.hits)
    )
    # Failed attempts must count even if the request subsequently rolls back.
    db.commit()
    if count > max_hits:
        raise HTTPException(429, "Try again in a minute")


def limit(request: Request, db: DB) -> None:
    # Uvicorn resolves trusted proxies; never parse arbitrary forwarding headers here.
    client_ip = request.client.host if request.client else "unknown"
    _hit_window(db, client_ip, "", 30)


def write_limit(request: Request, db: DB) -> None:
    client_ip = request.client.host if request.client else "unknown"
    _hit_window(db, client_ip, "write", 120)


def identify(request: Request, db: Session, kind="access") -> User:
    raw = request.cookies.get(kind, "")
    if not raw and kind == "access":
        scheme, _, token = request.headers.get("Authorization", "").partition(" ")
        if scheme.lower() == "bearer":
            raw = token.strip()
    try:
        claims = jwt.decode(raw, secret, algorithms=["HS256"])
        if claims["kind"] != kind:
            raise ValueError
        user = db.get(User, UUID(claims["sub"]), with_for_update=kind == "refresh")
        if user and user.session_id == UUID(claims["sid"]):
            return user
    except (jwt.InvalidTokenError, ValueError, KeyError, TypeError):
        pass
    raise HTTPException(401, "Sign in required")


def current(request: Request, db: DB, x_business_id: UUID | None = Header(None)):
    user = identify(request, db)
    q = (
        select(Business, Member.role)
        .join(Member)
        .where(Member.user_id == user.id)
        .order_by(Member.created_at)
    )
    if x_business_id:
        q = q.where(Business.id == x_business_id)
    row = db.execute(q).first()
    if not row:
        raise HTTPException(403, "Access denied")
    return user, *row


def require(*roles: str):
    def check(context=Depends(current)):
        if context[2] not in roles:
            raise HTTPException(403, "Access denied")
        return context

    return check
