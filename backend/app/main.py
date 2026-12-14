import os, time, jwt
from uuid import UUID, uuid4
from threading import Lock
from typing import Annotated
from fastapi import (
    FastAPI,
    Depends,
    HTTPException,
    Request,
    Response,
    Header,
    APIRouter,
)
from sqlalchemy.orm import Session
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from pydantic import BaseModel, EmailStr, Field, StringConstraints
from .models import User, Member, Business, Audit, engine

app = FastAPI()
secret = os.environ["JWT_SECRET"]
if len(secret) < 32:
    raise RuntimeError("Set a strong JWT_SECRET")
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


def database():
    with Session(engine) as db:
        yield db


DB = Annotated[Session, Depends(database)]
attempts = {}
lock = Lock()


def limit(request: Request):
    key = (request.client.host, int(time.time() / 60))
    with lock:
        for k in list(attempts):
            if k[1] != key[1]:
                del attempts[k]
        attempts[key] = attempts.get(key, 0) + 1
        if attempts[key] > 30:
            raise HTTPException(429, "Try again in a minute")


auth = APIRouter(prefix="/api/v1/auth", dependencies=[Depends(limit)])


def create(db: Session, user: User, data: Company):
    b = Business(**data.model_dump())
    db.add(b)
    db.flush()
    db.add(Member(user_id=user.id, business_id=b.id, role="Owner"))
    db.add(Audit(user_id=user.id, business_id=b.id, action="business.created"))
    return b


def issue(db: Session, user: User, response: Response):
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


def identify(request: Request, db: Session, kind="access") -> User:
    try:
        claims = jwt.decode(request.cookies.get(kind, ""), secret, algorithms=["HS256"])
        user = db.get(User, UUID(claims["sub"]), with_for_update=kind == "refresh")
        if user and claims["kind"] == kind and user.session_id == UUID(claims["sid"]):
            return user
    except (jwt.InvalidTokenError, ValueError, KeyError):
        pass
    raise HTTPException(401, "Sign in required")


@auth.post("/refresh")
def refresh(request: Request, response: Response, db: DB):
    return issue(db, identify(request, db, "refresh"), response)


@auth.post("/logout")
def logout(request: Request, response: Response, db: DB):
    user = identify(request, db, "refresh")
    user.session_id = None
    db.commit()
    for key in ("access", "refresh"):
        response.delete_cookie(key, secure=True, httponly=True)


app.include_router(auth)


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


@app.get("/api/v1/businesses")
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


@app.post("/api/v1/businesses", status_code=201)
def add(data: Company, db: DB, context=Depends(require("Owner"))):
    b = create(db, context[0], data)
    db.commit()
    db.refresh(b)
    return b
