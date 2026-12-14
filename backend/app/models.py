import os
from datetime import datetime
from uuid import UUID, uuid4

from dotenv import load_dotenv
from sqlalchemy import DateTime, Enum, ForeignKey, UniqueConstraint, create_engine, func
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column

load_dotenv()
engine = create_engine(os.environ["DATABASE_URL"])


class Base(DeclarativeBase):
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now()
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now()
    )


class User(Base):
    __tablename__ = "users"
    email: Mapped[str] = mapped_column(unique=True)
    name: Mapped[str]
    password_hash: Mapped[str]
    session_id: Mapped[UUID | None]


class Business(Base):
    __tablename__ = "businesses"
    name: Mapped[str]
    contact: Mapped[str]
    category: Mapped[str]
    location: Mapped[str]


class Member(Base):
    __tablename__ = "business_members"
    __table_args__ = (UniqueConstraint("user_id", "business_id"),)
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    business_id: Mapped[UUID] = mapped_column(ForeignKey("businesses.id"))
    role: Mapped[str] = mapped_column(
        Enum(
            "Owner",
            "Manager",
            "Cashier",
            "Storekeeper",
            native_enum=False,
            create_constraint=True,
        )
    )


class Audit(Base):
    __tablename__ = "audit_logs"
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    business_id: Mapped[UUID] = mapped_column(ForeignKey("businesses.id"))
    action: Mapped[str]


class AuthWindow(Base):
    __tablename__ = "auth_windows"
    client_key: Mapped[str] = mapped_column(unique=True)
    minute: Mapped[int] = mapped_column(index=True)
    hits: Mapped[int]
