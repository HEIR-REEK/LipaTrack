from decimal import Decimal
from hashlib import sha256
from typing import Annotated, Literal
from uuid import UUID, uuid4
from fastapi import APIRouter, Depends, Header, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import select, func
from sqlalchemy.orm import Session
from .dependencies import DB, require, write_limit
from .inventory import Input, Amount, Money, Text, locked, unit_for, record
from .models import Audit, Customer, Sale, SaleItem, Debt
from .algorithms.sales import calculate

router = APIRouter(prefix="/api/v1")
Staff = Annotated[tuple, Depends(require("Owner", "Manager", "Cashier"))]


class Contact(Input):
    name: Text
    phone: str = Field(default="", max_length=40)
    location: str = Field(default="", max_length=160)
    notes: str = Field(default="", max_length=1000)


class Line(BaseModel):
    product_id: UUID
    quantity: Amount = Field(gt=0)
    unit: Text
    expected_price: Money | None = None


class Order(BaseModel):
    sale_type: Literal["CASH", "CREDIT"]
    customer_id: UUID | None = None
    items: list[Line] = Field(min_length=1, max_length=100)
    discount: Money = Decimal("0")


def customer(db: Session, bid: UUID, cid: UUID) -> Customer:
    c = db.scalar(select(Customer).filter_by(business_id=bid, id=cid))
    if not c:
        raise HTTPException(404, "Customer not found")
    return c


@router.get("/customers")
def contacts(db: DB, ctx: Staff):
    return db.scalars(
        select(Customer).filter_by(business_id=ctx[1].id).order_by(Customer.name)
    ).all()


@router.post("/customers", status_code=201)
def add_customer(data: Contact, db: DB, ctx: Staff):
    c = Customer(business_id=ctx[1].id, **data.model_dump())
    db.add(c)
    db.commit()
    db.refresh(c)
    return c


@router.get("/customers/{cid}")
def get_customer(cid: UUID, db: DB, ctx: Staff):
    return customer(db, ctx[1].id, cid)


@router.put("/customers/{cid}")
def edit_customer(cid: UUID, data: Contact, db: DB, ctx: Staff):
    c = customer(db, ctx[1].id, cid)
    for key, value in data.model_dump().items():
        setattr(c, key, value)
    db.commit()
    db.refresh(c)
    return c


def summary(s: Sale):
    return dict(
        id=s.id,
        customer_id=s.customer_id,
        customer_name=s.customer_name,
        sale_type=s.sale_type,
        created_at=s.created_at,
        total=str(s.total),
        discount=format(s.discount, ".2f"),
    )


def receipt(db: Session, s: Sale):
    lines = db.scalars(
        select(SaleItem)
        .filter_by(business_id=s.business_id, sale_id=s.id)
        .order_by(SaleItem.position)
    )
    return dict(
        **summary(s),
        items=[
            dict(
                product_id=l.product_id,
                name=l.name,
                unit=l.unit,
                quantity=format(l.quantity, ".6f"),
                unit_price=str(l.unit_price),
                line_total=str(l.line_total),
            )
            for l in lines
        ],
    )


@router.get("/sales")
def history(db: DB, ctx: Staff, customer_id: UUID | None = None):
    q = select(Sale).filter_by(business_id=ctx[1].id)
    if customer_id:
        q = q.filter_by(customer_id=customer_id)
    return [summary(s) for s in db.scalars(q.order_by(Sale.created_at.desc()))]


@router.get("/sales/{sid}")
def get_sale(sid: UUID, db: DB, ctx: Staff):
    s = db.scalar(select(Sale).filter_by(business_id=ctx[1].id, id=sid))
    if not s:
        raise HTTPException(404, "Sale not found")
    return receipt(db, s)


@router.post("/sales", status_code=201, dependencies=[Depends(write_limit)])
def sell(
    data: Order,
    db: DB,
    ctx: Staff,
    idempotency_key: Annotated[
        str, Header(min_length=1, max_length=128, pattern=r"^\S+$")
    ],
):
    user, b, role = ctx
    bid = b.id
    if data.discount and role not in ("Owner", "Manager"):
        raise HTTPException(403, "Discount requires owner or manager")
    if data.sale_type == "CREDIT" and not data.customer_id:
        raise HTTPException(422, "Choose a customer for credit")
    fingerprint = sha256(data.model_dump_json().encode()).hexdigest()
    # Serialize retries before reading stock, including simultaneous first submissions.
    lock = int.from_bytes(
        sha256(f"{bid}:{idempotency_key}".encode()).digest()[:8], signed=True
    )
    db.execute(select(func.pg_advisory_xact_lock(lock)))
    prior = db.scalar(
        select(Sale).filter_by(business_id=bid, request_key=idempotency_key)
    )
    if prior:
        if prior.fingerprint != fingerprint or prior.user_id != user.id:
            raise HTTPException(409, "This key already identifies a different sale")
        return receipt(db, prior)
    name = customer(db, bid, data.customer_id).name if data.customer_id else "Walk-in"
    sid = uuid4()
    lines = []
    total = Decimal("0.00")
    # Every cart locks products in UUID order to avoid deadlocks. Keep original display order.
    for pos, line in sorted(enumerate(data.items), key=lambda pair: pair[1].product_id):
        p, balance, target = locked(db, bid, line.product_id)
        if line.expected_price is not None and p.price != line.expected_price:
            raise HTTPException(409, "Price changed. Reload and review the cart.")
        source = unit_for(db, bid, line.unit)
        qty, amount = calculate(line.quantity, source, target, p.price)
        record(db, p, balance, user.id, -qty, "sale", str(sid))
        total += amount
        lines.append(
            SaleItem(
                business_id=bid,
                product_id=p.id,
                sale_id=sid,
                name=p.name,
                quantity=qty,
                unit=target.name,
                unit_price=p.price,
                line_total=amount,
                position=pos,
            )
        )
    total -= data.discount
    if total <= 0:
        raise HTTPException(422, "Discount must be smaller than subtotal")
    s = Sale(
        id=sid,
        business_id=bid,
        user_id=user.id,
        request_key=idempotency_key,
        fingerprint=fingerprint,
        customer_id=data.customer_id,
        customer_name=name,
        sale_type=data.sale_type,
        total=total,
        discount=data.discount,
    )
    db.add(s)
    db.flush()
    db.add_all(lines)
    if data.sale_type == "CREDIT":
        db.add(
            Debt(
                business_id=bid,
                customer_id=data.customer_id,
                sale_id=sid,
                original_amount=total,
                status="UNPAID",
            )
        )
    db.add(
        Audit(
            business_id=bid,
            user_id=user.id,
            action=f"sale.recorded:{sid}:{data.sale_type}:{total}",
        )
    )
    if data.discount > 0:
        db.add(
            Audit(
                business_id=bid,
                user_id=user.id,
                action=f"sale.discount:{sid}:{data.discount}",
            )
        )
    db.flush()
    result = receipt(db, s)
    db.commit()
    return result
