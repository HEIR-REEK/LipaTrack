from .units import seed_units
import time
from typing import Annotated
from uuid import uuid4

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from fastapi import (
    APIRouter,
    Depends,
    HTTPException,
    Request,
    Response,
)
from pydantic import BaseModel, EmailStr, Field, StringConstraints
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from .config import secret
from .dependencies import DB, current, identify, limit, require
from .models import Audit, Business, Member, User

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


def issue(db: Session, user: User, response: Response, action: str = "session.started"):
    audit_session(db, user, action)
    user.session_id = uuid4()
    for kind, seconds in [("access", 900), ("refresh", 604800)]:
        token = jwt.encode(
            dict(
                sub=str(user.id),
                sid=str(user.session_id),
                kind=kind,
                exp=int(time.time()) + seconds,
            ),
            secret,
            algorithm="HS256",
        )
        response.set_cookie(
            kind, token, max_age=seconds, httponly=True, secure=True, samesite="lax"
        )
    db.commit()
    return {"name": user.name}


@auth.post("/register", status_code=201)
def register(data: Register, db: DB, response: Response):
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
    return issue(db, user, response)


@auth.post("/login")
def login(data: Login, db: DB, response: Response):
    user = db.scalar(select(User).where(User.email == data.email.lower()))
    try:
        if user and hasher.verify(user.password_hash, data.password):
            return issue(db, user, response)
    except VerifyMismatchError:
        pass
    raise HTTPException(401, "Incorrect email or password")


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
        response.delete_cookie(key, secure=True, httponly=True)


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
