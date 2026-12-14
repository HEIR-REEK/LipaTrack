from datetime import date, datetime
from zoneinfo import ZoneInfo
from typing import Annotated, Literal
from uuid import UUID, uuid4
from itertools import groupby
from fastapi import APIRouter, Depends, HTTPException, Header
from pydantic import Field
from sqlalchemy import select, func
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session
from .models import LendingItem, Borrowing, ItemReturn, Customer, Audit
from .sales import Staff, customer
from .inventory import Input, Text
from .dependencies import DB, require

router = APIRouter(prefix="/api/v1")
Manager = Annotated[tuple, Depends(require("Owner", "Manager"))]
Quantity = Annotated[int, Field(strict=True, gt=0, le=2147483647)]
Key = Annotated[UUID | None, Header(alias="Idempotency-Key")]


class Item(Input):
    name: Text
    total: Quantity


class Loan(Input):
    item_id: UUID
    customer_id: UUID
    quantity: Quantity
    borrowed_on: date | None = None
    due_date: date
    condition: Text = "Good"


class Return(Input):
    quantity: Quantity
    condition: Literal["GOOD", "DAMAGED", "MISSING"]


def today() -> date:
    return datetime.now(ZoneInfo("Africa/Nairobi")).date()


def save(db: Session, obj):
    try:
        db.flush()
    except IntegrityError as e:
        if getattr(e.orig, "sqlstate", None) == "23505":
            raise HTTPException(409, "Duplicate item name or submission") from e
        raise
    result = {"id": obj.id}
    db.commit()
    return result


def lock_item(db: Session, bid: UUID, item_id: UUID) -> LendingItem:
    item = db.scalar(
        select(LendingItem).filter_by(business_id=bid, id=item_id).with_for_update()
    )
    if not item:
        raise HTTPException(404, "Lending item not found")
    return item


@router.get("/items-for-lending")
def items(db: DB, ctx: Staff):
    return db.scalars(
        select(LendingItem).filter_by(business_id=ctx[1].id).order_by(LendingItem.name)
    ).all()


@router.post("/items-for-lending", status_code=201)
def add(data: Item, db: DB, ctx: Manager):
    item = LendingItem(business_id=ctx[1].id, available=data.total, **data.model_dump())
    db.add(item)
    return save(db, item)


@router.put("/items-for-lending/{item_id}")
def edit(item_id: UUID, data: Item, db: DB, ctx: Manager):
    user, b, _ = ctx
    item = lock_item(db, b.id, item_id)
    # Only usable items can be removed from the pool. Losses remain accounted for.
    available = data.total - item.total + item.available
    if available < 0:
        raise HTTPException(422, "Cannot remove more than the available quantity")
    db.add(
        Audit(
            business_id=b.id,
            user_id=user.id,
            action=f"lending.adjusted:{item_id}:{item.total}:{data.total}",
        )
    )
    item.available = available
    item.total = data.total
    item.name = data.name
    return save(db, item)


@router.post("/borrowings", status_code=201)
def borrow(data: Loan, db: DB, ctx: Staff, key: Key = None):
    user, b, _ = ctx
    item = lock_item(db, b.id, data.item_id)
    customer(db, b.id, data.customer_id)
    if key:
        previous = db.scalar(
            select(Borrowing).filter_by(business_id=b.id, request_key=key)
        )
        if previous:
            if previous.user_id != user.id or any(
                getattr(previous, k) != v
                for k, v in data.model_dump(exclude_none=True).items()
            ):
                raise HTTPException(409, "Key already used")
            return {"id": previous.id}
    start = data.borrowed_on or today()
    if start > today() or data.due_date < start:
        raise HTTPException(422, "Check borrowing and return dates")
    if data.quantity > item.available:
        raise HTTPException(422, "Insufficient available items")
    item.available -= data.quantity
    loan = Borrowing(
        business_id=b.id,
        user_id=user.id,
        borrowed_on=start,
        request_key=key or uuid4(),
        **data.model_dump(exclude={"borrowed_on"}),
    )
    db.add(loan)
    return save(db, loan)


@router.post("/borrowings/{loan_id}/returns", status_code=201)
def receive(loan_id: UUID, data: Return, db: DB, ctx: Staff, key: Key = None):
    user, b, _ = ctx
    loan = db.scalar(
        select(Borrowing).filter_by(business_id=b.id, id=loan_id).with_for_update()
    )
    if not loan:
        raise HTTPException(404, "Borrowing not found")
    if key:
        previous = db.scalar(
            select(ItemReturn).filter_by(business_id=b.id, request_key=key)
        )
        if previous:
            if (
                previous.borrowing_id,
                previous.user_id,
                previous.quantity,
                previous.condition,
            ) != (loan_id, user.id, data.quantity, data.condition):
                raise HTTPException(409, "Key already used")
            return {"id": previous.id}
    accounted = db.scalar(
        select(func.coalesce(func.sum(ItemReturn.quantity), 0)).filter_by(
            business_id=b.id, borrowing_id=loan_id
        )
    )
    if data.quantity > loan.quantity - accounted:
        raise HTTPException(422, "Quantity exceeds outstanding items")
    if data.condition == "GOOD":
        item = lock_item(db, b.id, loan.item_id)
        item.available += data.quantity
    entry = ItemReturn(
        business_id=b.id,
        user_id=user.id,
        borrowing_id=loan_id,
        request_key=key or uuid4(),
        created_at=func.clock_timestamp(),
        **data.model_dump(),
    )
    db.add(entry)
    return save(db, entry)


@router.get("/borrowings")
def loans(db: DB, ctx: Staff, customer_id: UUID | None = None):
    bid = ctx[1].id
    q = (
        select(Borrowing, Customer.name, LendingItem.name, ItemReturn)
        .select_from(Borrowing)
        .join(Customer, Customer.id == Borrowing.customer_id)
        .join(LendingItem, LendingItem.id == Borrowing.item_id)
        .outerjoin(
            ItemReturn,
            (ItemReturn.borrowing_id == Borrowing.id) & (ItemReturn.business_id == bid),
        )
        .where(
            Borrowing.business_id == bid,
            Customer.business_id == bid,
            LendingItem.business_id == bid,
        )
        .order_by(Borrowing.borrowed_on.desc(), Borrowing.id, ItemReturn.created_at)
    )
    if customer_id:
        q = q.where(Borrowing.customer_id == customer_id)
    result = []
    now = today()
    # Derive overdue at read time so midnight does not require a scheduled job.
    for (loan, name, item), rows in groupby(db.execute(q), key=lambda r: tuple(r[:3])):
        returns = [
            dict(quantity=r.quantity, condition=r.condition, created_at=r.created_at)
            for *_, r in rows
            if r
        ]
        remaining = loan.quantity - sum(r["quantity"] for r in returns)
        if remaining == 0:
            status = "RETURNED"
        elif loan.due_date < now:
            status = "OVERDUE"
        elif returns:
            status = "PARTIALLY_RETURNED"
        else:
            status = "OUT"
        result.append(
            dict(
                id=loan.id,
                item_id=loan.item_id,
                item=item,
                customer_id=loan.customer_id,
                customer=name,
                quantity=loan.quantity,
                condition=loan.condition,
                borrowed_on=loan.borrowed_on,
                due_date=loan.due_date,
                outstanding=remaining,
                status=status,
                returns=returns,
            )
        )
    return result
