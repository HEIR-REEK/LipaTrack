from itertools import groupby
from decimal import Decimal, localcontext
from typing import Annotated, Literal
from uuid import UUID, uuid4
from fastapi import APIRouter, Depends, Header, HTTPException
from pydantic import Field
from sqlalchemy import select, func
from sqlalchemy.orm import Session
from sqlalchemy.exc import IntegrityError
from .dependencies import DB, write_limit
from .sales import Staff
from .inventory import Input
from .models import Customer, Debt, Payment, Audit, Notification
from .notifications_worker import format_ksh

router = APIRouter(prefix="/api/v1/debts")
Status = Literal["UNPAID", "PARTIALLY_PAID", "PAID"]


class Repayment(Input):
    amount: Decimal = Field(gt=0, max_digits=30, decimal_places=2)
    method: Literal["CASH", "MPESA"]
    reference: str | None = Field(default=None, max_length=100)


def outstanding(debt: Debt, paid: Decimal) -> Decimal:
    with localcontext() as ctx:
        ctx.prec = 32
        return debt.original_amount - paid


def summary(debt: Debt, name: str, paid: Decimal) -> dict:
    return dict(
        id=debt.id,
        sale_id=debt.sale_id,
        customer_id=debt.customer_id,
        customer_name=name,
        created_at=debt.created_at,
        original_amount=str(debt.original_amount),
        amount_paid=format(paid, ".2f"),
        balance=format(outstanding(debt, paid), ".2f"),
        status=debt.status,
    )


def history(p: Payment) -> dict:
    return dict(
        id=p.id,
        amount=format(p.amount, ".2f"),
        method=p.method,
        reference=p.reference,
        verification=p.verification,
        created_at=p.created_at,
    )


def query(bid: UUID):
    return (
        select(Debt, Customer.name)
        .join(Customer, Customer.id == Debt.customer_id)
        .where(Debt.business_id == bid, Customer.business_id == bid)
    )


@router.get("")
def debts(
    db: DB,
    ctx: Staff,
    status: Status | None = None,
    customer_id: UUID | None = None,
    include_payments: bool = False,
):
    bid = ctx[1].id
    if include_payments:
        if not customer_id:
            raise HTTPException(422, "Select a customer for payment history")
        scoped = query(bid).where(Debt.customer_id == customer_id)
        if status:
            scoped = scoped.where(Debt.status == status)
        return details(db, bid, scoped)
    paid = (
        select(Payment.debt_id, func.sum(Payment.amount).label("amount"))
        .where(Payment.business_id == bid)
        .group_by(Payment.debt_id)
        .subquery()
    )
    q = (
        query(bid)
        .outerjoin(paid, paid.c.debt_id == Debt.id)
        .add_columns(func.coalesce(paid.c.amount, 0))
        .order_by(Debt.created_at.desc())
    )
    if customer_id:
        q = q.where(Debt.customer_id == customer_id)
    if status:
        q = q.where(Debt.status == status)
    return [summary(d, name, total) for d, name, total in db.execute(q)]


def details(db: Session, bid: UUID, scoped) -> list[dict]:
    # One snapshot for the profile, including debts with no payments.
    q = (
        scoped.outerjoin(
            Payment, (Payment.debt_id == Debt.id) & (Payment.business_id == bid)
        )
        .add_columns(Payment)
        .order_by(Debt.created_at.desc(), Debt.id, Payment.created_at, Payment.id)
    )
    result = []
    with localcontext() as c:
        c.prec = 32
        for (debt, name), rows in groupby(
            db.execute(q), key=lambda row: (row[0], row[1])
        ):
            payments = [p for _, _, p in rows if p]
            total = sum((p.amount for p in payments), Decimal(0))
            result.append(
                dict(
                    **summary(debt, name, total),
                    payments=[history(p) for p in payments],
                )
            )
    return result


def detail(db: Session, bid: UUID, did: UUID) -> dict:
    rows = details(db, bid, query(bid).where(Debt.id == did))
    if not rows:
        raise HTTPException(404, "Debt not found")
    return rows[0]


@router.get("/{did}")
def get_debt(did: UUID, db: DB, ctx: Staff):
    return detail(db, ctx[1].id, did)


@router.post("/{did}/payments", status_code=201, dependencies=[Depends(write_limit)])
def repay(
    did: UUID,
    data: Repayment,
    db: DB,
    ctx: Staff,
    idempotency_key: Annotated[
        str, Header(min_length=1, max_length=128, pattern=r"^\S+$")
    ],
):
    user, b, _ = ctx
    bid = b.id
    # Lock first; under READ COMMITTED the subsequent aggregate sees the preceding writer.
    debt = db.scalar(select(Debt).filter_by(id=did, business_id=bid).with_for_update())
    if not debt:
        raise HTTPException(404, "Debt not found")
    prior = db.scalar(
        select(Payment).filter_by(business_id=bid, request_key=idempotency_key)
    )
    reference = data.reference or None
    if prior:
        if (
            prior.debt_id,
            prior.user_id,
            prior.amount,
            prior.method,
            prior.reference,
        ) != (did, user.id, data.amount, data.method, reference):
            raise HTTPException(409, "Key used for another repayment")
        return detail(db, bid, did)
    paid = db.scalar(
        select(func.coalesce(func.sum(Payment.amount), 0)).filter_by(
            business_id=bid, debt_id=did
        )
    )
    balance = outstanding(debt, paid)
    if data.amount > balance:
        raise HTTPException(422, "Payment exceeds the outstanding balance")
    pid = uuid4()
    db.add(
        Payment(
            created_at=func.clock_timestamp(),
            id=pid,
            business_id=bid,
            debt_id=did,
            user_id=user.id,
            request_key=idempotency_key,
            amount=data.amount,
            method=data.method,
            reference=reference,
            verification="MANUAL",
        )
    )
    db.add(Audit(business_id=bid, user_id=user.id, action=f"payment.recorded:{pid}"))
    customer_name = (
        db.scalar(select(Customer.name).filter_by(id=debt.customer_id, business_id=bid))
        or "Customer"
    )
    method_label = "M-Pesa (manual)" if data.method == "MPESA" else "Cash (manual)"
    new_status = "PAID" if balance == data.amount else "PARTIALLY_PAID"
    db.add(
        Notification(
            business_id=bid,
            kind="NEW_REPAYMENT",
            title=f"Repayment received: {customer_name}",
            body=(
                f"{format_ksh(data.amount)} via {method_label}. "
                f"Status: {new_status.replace('_', ' ')}."
            ),
            entity_id=did,
            dedupe_key=f"repayment:{pid}",
        )
    )
    debt.status = new_status
    try:
        db.flush()
    except IntegrityError as exc:
        if getattr(exc.orig, "sqlstate", None) == "23505":
            raise HTTPException(409, "Payment key already used") from exc
        raise
    result = detail(db, bid, did)
    db.commit()
    return result
