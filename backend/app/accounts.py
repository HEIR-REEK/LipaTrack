from .units import seed_units
import hashlib
import secrets
import time
from datetime import datetime, timedelta, timezone
from typing import Annotated
from uuid import UUID, uuid4

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from fastapi import (
    APIRouter,
    BackgroundTasks,
    Depends,
    HTTPException,
    Request,
    Response,
)
from pydantic import BaseModel, EmailStr, Field, StringConstraints
from sqlalchemy import func, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from .config import secret
from .dependencies import DB, current, identify, limit, require
from .emailer import send_password_reset
from .models import Audit, Business, Member, PasswordReset, User

router = APIRouter()
hasher = PasswordHasher()
Text = Annotated[
    str, StringConstraints(strip_whitespace=True, min_length=1, max_length=160)
]


class Company(BaseModel):
    name: Text
    contact: Text
    location: Text
    category: Text


class Login(BaseModel):
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)


class Register(Login):
    owner: Text
    business: Company


class ForgotPassword(BaseModel):
    email: EmailStr


class ResetPassword(BaseModel):
    token: str = Field(min_length=20, max_length=200)
    password: str = Field(min_length=8, max_length=128)


class ChangePassword(BaseModel):
    current_password: str = Field(min_length=8, max_length=128)
    new_password: str = Field(min_length=8, max_length=128)


class RefreshToken(BaseModel):
    refresh_token: str = Field(min_length=20, max_length=4096)


RESET_MINUTES = 30
RESET_COOLDOWN_SECONDS = 60


def _token_hash(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


auth = APIRouter(prefix="/api/v1/auth", dependencies=[Depends(limit)])


def create(db: Session, user: User, data: Company):
    b = Business(**data.model_dump())
    db.add(b)
    db.flush()
    seed_units(db, b.id)
    db.add(Member(user_id=user.id, business_id=b.id, role="Owner"))
    db.add(Audit(user_id=user.id, business_id=b.id, action="business.created"))
    return b


def audit_session(db: Session, user: User, action: str) -> None:
    for business_id in db.scalars(
        select(Member.business_id).where(Member.user_id == user.id)
    ):
        db.add(Audit(user_id=user.id, business_id=business_id, action=action))


ACCESS_SECONDS = 900
REFRESH_SECONDS = 604800


def _token_pair(user: User) -> tuple[str, str]:
    def sign(kind: str, seconds: int) -> str:
        return jwt.encode(
            dict(
                sub=str(user.id),
                sid=str(user.session_id),
                kind=kind,
                exp=int(time.time()) + seconds,
            ),
            secret,
            algorithm="HS256",
        )

    return sign("access", ACCESS_SECONDS), sign("refresh", REFRESH_SECONDS)


def _start_session(db: Session, user: User, action: str) -> tuple[str, str]:
    audit_session(db, user, action)
    user.session_id = uuid4()
    return _token_pair(user)


def issue(db: Session, user: User, response: Response, action: str = "session.started"):
    """Web login: session cookies for the browser."""
    access, refresh = _start_session(db, user, action)
    response.set_cookie(
        "access",
        access,
        max_age=ACCESS_SECONDS,
        httponly=True,
        secure=True,
        samesite="lax",
    )
    response.set_cookie(
        "refresh",
        refresh,
        max_age=REFRESH_SECONDS,
        httponly=True,
        secure=True,
        samesite="lax",
    )
    db.commit()
    return {"name": user.name}


def issue_tokens(db: Session, user: User, action: str = "session.started"):
    """Mobile login: JSON tokens stored in the device's secure storage."""
    access, refresh = _start_session(db, user, action)
    db.commit()
    return dict(
        access_token=access,
        refresh_token=refresh,
        token_type="Bearer",
        expires_in=ACCESS_SECONDS,
    )


def _register_account(data: Register, db: Session) -> User:
    user = User(
        email=data.email.lower(),
        name=data.owner,
        password_hash=hasher.hash(data.password),
    )
    db.add(user)
    try:
        db.flush()
    except IntegrityError:
        raise HTTPException(409, "Email already registered")
    create(db, user, data.business)
    return user


def _current_password_ok(user: User, password: str) -> bool:
    try:
        return hasher.verify(user.password_hash, password)
    except VerifyMismatchError:
        return False


@auth.post("/register", status_code=201)
def register(data: Register, db: DB, response: Response):
    return issue(db, _register_account(data, db), response)


def _authenticate(data: Login, db: Session) -> User:
    user = db.scalar(select(User).where(User.email == data.email.lower()))
    if user and _current_password_ok(user, data.password):
        return user
    raise HTTPException(401, "Incorrect email or password")


def token_user(
    token: str, db: Session, kind: str, lock: bool = False
) -> User:
    try:
        claims = jwt.decode(token, secret, algorithms=["HS256"])
        if claims["kind"] != kind:
            raise ValueError
        user = db.get(User, UUID(claims["sub"]), with_for_update=lock)
        if user and user.session_id == UUID(claims["sid"]):
            return user
    except (jwt.InvalidTokenError, ValueError, KeyError, TypeError):
        pass
    raise HTTPException(401, "Sign in required")


@auth.post("/login")
def login(data: Login, db: DB, response: Response):
    return issue(db, _authenticate(data, db), response)


@auth.post("/token")
def token_login(data: Login, db: DB):
    return issue_tokens(db, _authenticate(data, db))


@auth.post("/token/register", status_code=201)
def token_register(data: Register, db: DB):
    return issue_tokens(db, _register_account(data, db))


@auth.post("/token/refresh")
def token_refresh(data: RefreshToken, db: DB):
    return issue_tokens(
        db, token_user(data.refresh_token, db, "refresh", lock=True), "session.refreshed"
    )


@auth.post("/token/logout")
def token_logout(data: RefreshToken, db: DB):
    try:
        user = token_user(data.refresh_token, db, "refresh", lock=True)
    except HTTPException:
        return {"detail": "Signed out"}
    audit_session(db, user, "session.ended")
    user.session_id = None
    db.commit()
    return {"detail": "Signed out"}


@auth.post("/token/change-password")
def token_change_password(
    data: ChangePassword, request: Request, db: DB
):
    user = identify(request, db)
    if not _current_password_ok(user, data.current_password):
        raise HTTPException(400, "Current password is incorrect.")
    if data.new_password == data.current_password:
        raise HTTPException(
            422, "Choose a password different from the current one."
        )
    user.password_hash = hasher.hash(data.new_password)
    audit_session(db, user, "password.changed")
    return issue_tokens(db, user, "session.rotated")


@auth.post("/refresh")
def refresh(request: Request, response: Response, db: DB):
    return issue(db, identify(request, db, "refresh"), response, "session.refreshed")


@auth.post("/logout")
def logout(request: Request, response: Response, db: DB):
    user = identify(request, db, "refresh")
    audit_session(db, user, "session.ended")
    user.session_id = None
    db.commit()
    for key in ("access", "refresh"):
        response.delete_cookie(key, secure=True, httponly=True, samesite="lax")


@auth.post("/forgot-password", status_code=202)
def forgot_password(
    data: ForgotPassword, background: BackgroundTasks, db: DB
):
    """Always return the same response so account existence is not revealed."""
    generic = {
        "detail": "If that email is registered, a reset link is on its way."
    }
    user = db.scalar(select(User).where(User.email == data.email.lower()))
    if not user:
        return generic

    now = datetime.now(timezone.utc)
    last = db.scalar(
        select(PasswordReset)
        .filter_by(user_id=user.id)
        .order_by(PasswordReset.created_at.desc())
        .limit(1)
    )
    if last and last.created_at > now - timedelta(seconds=RESET_COOLDOWN_SECONDS):
        return generic

    # Only one reset link can be outstanding at a time.
    db.execute(
        update(PasswordReset)
        .where(PasswordReset.user_id == user.id, PasswordReset.used_at.is_(None))
        .values(used_at=func.now())
    )
    token = secrets.token_urlsafe(32)
    db.add(
        PasswordReset(
            user_id=user.id,
            token_hash=_token_hash(token),
            expires_at=now + timedelta(minutes=RESET_MINUTES),
        )
    )
    audit_session(db, user, "password.reset_requested")
    db.commit()
    # The plaintext token is never stored or logged in production.
    background.add_task(send_password_reset, user.email, token, RESET_MINUTES)
    return generic


@auth.post("/reset-password")
def reset_password(data: ResetPassword, response: Response, db: DB):
    now = datetime.now(timezone.utc)
    row = db.scalar(
        select(PasswordReset)
        .where(PasswordReset.token_hash == _token_hash(data.token))
        .with_for_update()
    )
    if not row or row.used_at is not None or row.expires_at <= now:
        raise HTTPException(400, "This reset link is invalid or has expired.")

    user = db.get(User, row.user_id, with_for_update=True)
    if not user:
        raise HTTPException(400, "This reset link is invalid or has expired.")

    user.password_hash = hasher.hash(data.password)
    user.session_id = None  # sign out every existing device
    row.used_at = func.now()
    db.execute(
        update(PasswordReset)
        .where(
            PasswordReset.user_id == user.id,
            PasswordReset.used_at.is_(None),
            PasswordReset.id != row.id,
        )
        .values(used_at=func.now())
    )
    audit_session(db, user, "password.reset")
    db.commit()
    for key in ("access", "refresh"):
        response.delete_cookie(key, secure=True, httponly=True, samesite="lax")
    return {"detail": "Password updated. Sign in with your new password."}


@auth.post("/change-password")
def change_password(
    data: ChangePassword, request: Request, response: Response, db: DB
):
    user = identify(request, db)
    if not _current_password_ok(user, data.current_password):
        raise HTTPException(400, "Current password is incorrect.")
    if data.new_password == data.current_password:
        raise HTTPException(
            422, "Choose a password different from the current one."
        )

    user.password_hash = hasher.hash(data.new_password)
    audit_session(db, user, "password.changed")
    # Rotate the session so other signed-in devices are logged out.
    return issue(db, user, response, "session.rotated")


router.include_router(auth)


@router.get("/api/v1/businesses")
def businesses(db: DB, context=Depends(current)):
    user, b, role = context
    return dict(
        user=user.name,
        current=b,
        role=role,
        businesses=db.scalars(
            select(Business).join(Member).where(Member.user_id == user.id)
        ).all(),
    )


@router.post("/api/v1/businesses", status_code=201)
def add(data: Company, db: DB, context=Depends(require("Owner"))):
    b = create(db, context[0], data)
    db.commit()
    db.refresh(b)
    return b


@router.get("/api/v1/audit-logs")
def audit_logs(
    db: DB,
    context=Depends(require("Owner", "Manager")),
    prefix: str | None = None,
    limit_rows: int = 100,
):
    bid = context[1].id
    capped = max(1, min(limit_rows, 200))
    q = (
        select(Audit, User.name)
        .join(User, User.id == Audit.user_id)
        .where(Audit.business_id == bid)
        .order_by(Audit.created_at.desc(), Audit.id.desc())
        .limit(capped)
    )
    if prefix:
        q = q.where(Audit.action.startswith(prefix))
    return [
        dict(
            id=a.id,
            user_id=a.user_id,
            user_name=user_name,
            action=a.action,
            created_at=a.created_at,
        )
        for a, user_name in db.execute(q)
    ]
