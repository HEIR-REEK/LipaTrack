from datetime import datetime, date
from uuid import UUID, uuid4

from sqlalchemy import (
    DateTime,
    Enum,
    ForeignKey,
    Index,
    UniqueConstraint,
    create_engine,
    func,
)
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column

from .config import database_url

engine = create_engine(database_url())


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


class PasswordReset(Base):
    __tablename__ = "password_resets"
    __table_args__ = (
        UniqueConstraint("token_hash"),
        Index("ix_password_resets_user_created", "user_id", "created_at"),
    )
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"), index=True)
    # Only the SHA-256 hash of the emailed token is stored.
    token_hash: Mapped[str]
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


from decimal import Decimal
from sqlalchemy import Numeric, CheckConstraint


class Owned(Base):
    __abstract__ = True
    business_id: Mapped[UUID] = mapped_column(ForeignKey("businesses.id"), index=True)


class Category(Owned):
    __tablename__ = "product_categories"
    __table_args__ = (UniqueConstraint("business_id", "name"),)
    name: Mapped[str]


class Unit(Owned):
    __tablename__ = "units_of_measure"
    __table_args__ = (
        UniqueConstraint("business_id", "name"),
        CheckConstraint("factor > 0"),
    )
    name: Mapped[str]
    base: Mapped[str]
    factor: Mapped[Decimal] = mapped_column(Numeric(18, 6))
    decimals: Mapped[bool]


class Product(Owned):
    __tablename__ = "products"
    __table_args__ = (UniqueConstraint("business_id", "code"),)
    name: Mapped[str]
    code: Mapped[str | None]
    description: Mapped[str]
    category_id: Mapped[UUID] = mapped_column(ForeignKey("product_categories.id"))
    unit_id: Mapped[UUID] = mapped_column(ForeignKey("units_of_measure.id"))
    price: Mapped[Decimal] = mapped_column(Numeric(14, 2))
    cost: Mapped[Decimal] = mapped_column(Numeric(14, 2))
    threshold: Mapped[Decimal] = mapped_column(Numeric(18, 6))


class ProductRecord(Owned):
    __abstract__ = True
    product_id: Mapped[UUID] = mapped_column(ForeignKey("products.id"), index=True)


class Balance(ProductRecord):
    __tablename__ = "inventory_balances"
    __table_args__ = (UniqueConstraint("product_id"), CheckConstraint("quantity >= 0"))
    quantity: Mapped[Decimal] = mapped_column(Numeric(18, 6))


class Movement(ProductRecord):
    __tablename__ = "stock_movements"
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    quantity: Mapped[Decimal] = mapped_column(Numeric(18, 6))
    kind: Mapped[str]
    reason: Mapped[str]


class Purchase(ProductRecord):
    __tablename__ = "stock_purchases"
    movement_id: Mapped[UUID] = mapped_column(
        ForeignKey("stock_movements.id"), unique=True
    )
    cost: Mapped[Decimal] = mapped_column(Numeric(14, 2))


class Price(ProductRecord):
    __tablename__ = "price_history"
    price: Mapped[Decimal] = mapped_column(Numeric(14, 2))
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))


class Customer(Owned):
    __tablename__ = "customers"
    name: Mapped[str]
    phone: Mapped[str]
    location: Mapped[str]
    notes: Mapped[str]


class Sale(Owned):
    __tablename__ = "sales"
    __table_args__ = (
        UniqueConstraint("business_id", "request_key"),
        CheckConstraint("total > 0 AND discount >= 0"),
        Index("ix_sales_business_created", "business_id", "created_at"),
    )
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    customer_id: Mapped[UUID | None] = mapped_column(
        ForeignKey("customers.id"), index=True
    )
    customer_name: Mapped[str]
    sale_type: Mapped[str]
    request_key: Mapped[str]
    fingerprint: Mapped[str]
    total: Mapped[Decimal] = mapped_column(Numeric(30, 2))
    discount: Mapped[Decimal] = mapped_column(Numeric(14, 2))


class SaleItem(ProductRecord):
    __tablename__ = "sale_items"
    sale_id: Mapped[UUID] = mapped_column(ForeignKey("sales.id"), index=True)
    name: Mapped[str]
    quantity: Mapped[Decimal] = mapped_column(Numeric(18, 6))
    unit: Mapped[str]
    unit_price: Mapped[Decimal] = mapped_column(Numeric(14, 2))
    line_total: Mapped[Decimal] = mapped_column(Numeric(30, 2))
    position: Mapped[int]


class Debt(Owned):
    __tablename__ = "debts"
    __table_args__ = (
        Index("ix_debts_business_status_created", "business_id", "status", "created_at"),
    )
    sale_id: Mapped[UUID] = mapped_column(ForeignKey("sales.id"), unique=True)
    customer_id: Mapped[UUID] = mapped_column(ForeignKey("customers.id"), index=True)
    original_amount: Mapped[Decimal] = mapped_column(Numeric(30, 2))
    status: Mapped[str]


class Payment(Owned):
    __tablename__ = "payments"
    __table_args__ = (
        UniqueConstraint("business_id", "request_key"),
        CheckConstraint("amount > 0"),
        CheckConstraint("method IN ('CASH','MPESA')"),
        CheckConstraint("verification IN ('MANUAL','PROVIDER_VERIFIED')"),
        Index("ix_payments_business_created", "business_id", "created_at"),
    )
    debt_id: Mapped[UUID] = mapped_column(ForeignKey("debts.id"), index=True)
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    amount: Mapped[Decimal] = mapped_column(Numeric(30, 2))
    method: Mapped[str]
    reference: Mapped[str | None]
    verification: Mapped[str]
    request_key: Mapped[str]


class LendingItem(Owned):
    __tablename__ = "items_for_lending"
    __table_args__ = (
        UniqueConstraint("business_id", "name"),
        CheckConstraint("total>=0 AND available BETWEEN 0 AND total"),
    )
    name: Mapped[str]
    total: Mapped[int]
    available: Mapped[int]


class Borrowing(Owned):
    __tablename__ = "borrowings"
    __table_args__ = (
        CheckConstraint("quantity>0"),
        CheckConstraint("due_date>=borrowed_on"),
        UniqueConstraint("business_id", "request_key"),
        Index("ix_borrowings_business_due", "business_id", "due_date"),
    )
    item_id: Mapped[UUID] = mapped_column(
        ForeignKey("items_for_lending.id"), index=True
    )
    customer_id: Mapped[UUID] = mapped_column(ForeignKey("customers.id"), index=True)
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    quantity: Mapped[int]
    borrowed_on: Mapped[date]
    due_date: Mapped[date]
    condition: Mapped[str]
    request_key: Mapped[UUID]


class ItemReturn(Owned):
    __tablename__ = "item_returns"
    __table_args__ = (
        CheckConstraint("quantity>0"),
        CheckConstraint("condition IN ('GOOD','DAMAGED','MISSING')"),
        UniqueConstraint("business_id", "request_key"),
    )
    borrowing_id: Mapped[UUID] = mapped_column(ForeignKey("borrowings.id"), index=True)
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    quantity: Mapped[int]
    condition: Mapped[str]
    request_key: Mapped[UUID]


class Notification(Owned):
    __tablename__ = "notifications"
    __table_args__ = (
        UniqueConstraint("business_id", "dedupe_key"),
        CheckConstraint(
            "kind IN ('LOW_STOCK','OVERDUE_DEBT','OVERDUE_BORROWING','NEW_REPAYMENT','DAILY_SUMMARY')"
        ),
        Index(
            "ix_notifications_business_read_created",
            "business_id",
            "read_at",
            "created_at",
        ),
    )
    kind: Mapped[str]
    title: Mapped[str]
    body: Mapped[str]
    entity_id: Mapped[UUID | None]
    dedupe_key: Mapped[str]
    read_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class MpesaRequest(Owned):
    __tablename__ = "mpesa_requests"
    __table_args__ = (
        UniqueConstraint("business_id", "request_key"),
        UniqueConstraint("checkout_request_id"),
        UniqueConstraint("mpesa_receipt"),
        CheckConstraint("amount > 0"),
        CheckConstraint(
            "status IN ('PENDING','CONFIRMED','FAILED','CANCELLED','RECONCILE_REQUIRED')"
        ),
        Index("ix_mpesa_requests_business_created", "business_id", "created_at"),
    )
    debt_id: Mapped[UUID] = mapped_column(ForeignKey("debts.id"), index=True)
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    phone: Mapped[str]
    amount: Mapped[Decimal] = mapped_column(Numeric(30, 2))
    request_key: Mapped[str]
    merchant_request_id: Mapped[str | None]
    checkout_request_id: Mapped[str | None]
    mpesa_receipt: Mapped[str | None]
    status: Mapped[str]
    result_code: Mapped[int | None]
    result_desc: Mapped[str | None]
    payment_id: Mapped[UUID | None] = mapped_column(
        ForeignKey("payments.id"), unique=True
    )
    callback_received_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True)
    )


class ReminderLog(Owned):
    __tablename__ = "reminder_logs"
    __table_args__ = (
        UniqueConstraint("business_id", "dedupe_key"),
        CheckConstraint("channel IN ('SMS','WHATSAPP')"),
        CheckConstraint("kind IN ('OVERDUE_DEBT','OVERDUE_BORROWING')"),
        CheckConstraint("status IN ('SENT','FAILED','SKIPPED_UNCONFIGURED')"),
        Index("ix_reminder_logs_business_created", "business_id", "created_at"),
    )
    customer_id: Mapped[UUID] = mapped_column(ForeignKey("customers.id"), index=True)
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    channel: Mapped[str]
    kind: Mapped[str]
    entity_id: Mapped[UUID]
    recipient: Mapped[str]
    message: Mapped[str]
    status: Mapped[str]
    provider_ref: Mapped[str | None]
    error: Mapped[str | None]
    dedupe_key: Mapped[str]
