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


def limit(request: Request, db: DB) -> None:
    # Uvicorn resolves trusted proxies; never parse arbitrary forwarding headers here.
    minute = int(time.time() // 60)
    key = hmac.digest(secret.encode(), request.client.host.encode(), "sha256").hex()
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
    # Failed logins must count even if authentication subsequently rolls back.
    db.commit()
    if count > 30:
        raise HTTPException(429, "Try again in a minute")


def identify(request: Request, db: Session, kind="access") -> User:
    try:
        claims = jwt.decode(request.cookies.get(kind, ""), secret, algorithms=["HS256"])
        user = db.get(User, UUID(claims["sub"]), with_for_update=kind == "refresh")
        if user and claims["kind"] == kind and user.session_id == UUID(claims["sid"]):
            return user
    except (jwt.InvalidTokenError, ValueError, KeyError):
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
