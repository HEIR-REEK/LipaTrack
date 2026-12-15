from decimal import Decimal, localcontext
from uuid import UUID
from typing import Annotated
from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.exc import IntegrityError
from pydantic import BaseModel, ConfigDict, Field, StringConstraints
from .dependencies import DB, current, require, write_limit
from .models import Audit, Unit, Product, Category, Balance, Movement, Price, Purchase

router = APIRouter(prefix="/api/v1")
Writer = Annotated[tuple, Depends(require("Owner", "Manager", "Storekeeper"))]
Reader = Annotated[tuple, Depends(current)]
Text = Annotated[
    str, StringConstraints(strip_whitespace=True, min_length=1, max_length=160)
]
Amount = Annotated[Decimal, Field(max_digits=18, decimal_places=6)]
Money = Annotated[Decimal, Field(max_digits=14, decimal_places=2, ge=0)]


class Input(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


class UnitInput(Input):
    name: Text
    base: Text
    factor: Amount = Field(gt=0)
    decimals: bool = False


class Details(Input):
    name: Text
    category: Text
    code: str | None = Field(default=None, max_length=100)
    description: str = Field(default="", max_length=1000)
    price: Money = Field(gt=0)
    cost: Money
    threshold: Amount = Field(ge=0)


class NewProduct(Details):
    unit: Text
    quantity: Amount = Field(ge=0)


class Change(Input):
    product_id: UUID
    quantity: Amount
    unit: Text | None = None
    reason: str = Field(default="", max_length=300)


def commit(db):
    try:
        db.commit()
    except IntegrityError:
        raise HTTPException(409, "Product code or unit already exists")


def unit_for(db, bid, name):
    unit = db.scalar(select(Unit).filter_by(business_id=bid, name=name))
    if not unit:
        raise HTTPException(422, "Unknown unit")
    return unit


@router.post("/units", status_code=201)
def custom(data: UnitInput, db: DB, ctx: Writer):
    bid = ctx[1].id
    base = unit_for(db, bid, data.base)
    if base.base != base.name:
        raise HTTPException(422, "Choose a base unit")
    db.add(Unit(business_id=bid, **data.model_dump()))
    commit(db)


def validate(q: Decimal, u: Unit):
    if not u.decimals and q != q.to_integral_value():
        raise HTTPException(422, f"Use whole numbers for {u.name}")
    if abs(q) >= 10**12 or q != q.quantize(Decimal("0.000001")):
        raise HTTPException(422, "Stock must fit 12 whole and 6 fractional digits")


def category(db, bid, name):
    db.execute(
        insert(Category).values(business_id=bid, name=name).on_conflict_do_nothing()
    )
    return db.scalar(select(Category.id).filter_by(business_id=bid, name=name))


def details(db, bid, data):
    return dict(
        **data.model_dump(
            include={"name", "description", "price", "cost", "threshold"}
        ),
        code=data.code or None,
        category_id=category(db, bid, data.category),
    )


def record(db, p, balance, user_id, q, kind, reason=""):
    if balance.quantity + q < 0:
        raise HTTPException(422, "Not enough stock")
    balance.quantity += q
    movement = Movement(
        business_id=p.business_id,
        product_id=p.id,
        user_id=user_id,
        quantity=q,
        kind=kind,
        reason=reason,
    )
    db.add(movement)
    if kind == "receipt":
        db.flush()
        db.add(
            Purchase(
                business_id=p.business_id,
                product_id=p.id,
                movement_id=movement.id,
                cost=p.cost,
            )
        )


def price_entry(db, p, uid):
    db.add(
        Price(business_id=p.business_id, product_id=p.id, price=p.price, user_id=uid)
    )


@router.post("/products", status_code=201)
def add(data: NewProduct, db: DB, ctx: Writer):
    user, b, _ = ctx
    unit = unit_for(db, b.id, data.unit)
    validate(data.quantity, unit)
    validate(data.threshold, unit)
    p = Product(business_id=b.id, unit_id=unit.id, **details(db, b.id, data))
    db.add(p)
    try:
        db.flush()
    except IntegrityError:
        raise HTTPException(409, "Product code already exists")
    balance = Balance(business_id=b.id, product_id=p.id, quantity=Decimal(0))
    db.add(balance)
    if data.quantity:
        record(db, p, balance, user.id, data.quantity, "opening")
    price_entry(db, p, user.id)
    pid = p.id
    commit(db)
    return {"id": pid}


def locked(db, bid, pid):
    # Serialize receipts, adjustments and price changes in the same lock order.
    row = db.execute(
        select(Product, Balance, Unit)
        .join(Balance, Balance.product_id == Product.id)
        .join(Unit, Unit.id == Product.unit_id)
        .where(
            Product.id == pid,
            Product.business_id == bid,
            Balance.business_id == bid,
            Unit.business_id == bid,
        )
        .with_for_update(of=[Product, Balance])
    ).first()
    if not row:
        raise HTTPException(404, "Product not found")
    return row


@router.put("/products/{pid}")
def edit(pid: UUID, data: Details, db: DB, ctx: Writer):
    user, b, _ = ctx
    p, _, unit = locked(db, b.id, pid)
    validate(data.threshold, unit)
    old = p.price
    for key, value in details(db, b.id, data).items():
        setattr(p, key, value)
    if old != p.price:
        price_entry(db, p, user.id)
        db.add(
            Audit(
                business_id=b.id,
                user_id=user.id,
                action=f"product.price_changed:{pid}:{old}:{p.price}",
            )
        )
    commit(db)


def change(db, ctx, data, kind):
    user, b, _ = ctx
    p, balance, unit = locked(db, b.id, data.product_id)
    source = unit_for(db, b.id, data.unit) if data.unit else unit
    if source.base != unit.base:
        raise HTTPException(422, "Incompatible units")
    validate(data.quantity, source)
    with localcontext() as c:
        c.prec = 60
        q = data.quantity * source.factor / unit.factor
        validate(q, unit)
        validate(balance.quantity + q, unit)
    if not q:
        raise HTTPException(422, "Quantity cannot be zero")
    record(db, p, balance, user.id, q, kind, data.reason)
    db.add(
        Audit(
            business_id=b.id,
            user_id=user.id,
            action=f"stock.{kind}:{data.product_id}:{q}",
        )
    )
    commit(db)


@router.post("/inventory/receipts", dependencies=[Depends(write_limit)])
def receipt(data: Change, db: DB, ctx: Writer):
    if data.quantity <= 0:
        raise HTTPException(422, "Enter a positive quantity")
    change(db, ctx, data, "receipt")


@router.post("/inventory/adjustments", dependencies=[Depends(write_limit)])
def adjust(data: Change, db: DB, ctx: Writer):
    if not data.reason:
        raise HTTPException(422, "Enter an adjustment reason")
    change(db, ctx, data, "adjustment")


def products(db, bid):
    rows = db.execute(
        select(Product, Category.name, Unit.name, Balance.quantity)
        .join(Category, Category.id == Product.category_id)
        .join(Unit, Unit.id == Product.unit_id)
        .join(Balance, Balance.product_id == Product.id)
        .where(
            Product.business_id == bid,
            Category.business_id == bid,
            Unit.business_id == bid,
            Balance.business_id == bid,
        )
        .order_by(Product.name, Product.id)
    )
    return [
        dict(
            id=p.id,
            name=p.name,
            category=category,
            code=p.code,
            description=p.description,
            price=str(p.price),
            cost=str(p.cost),
            threshold=str(p.threshold),
            quantity=str(q),
            unit=u,
            low=q <= p.threshold,
        )
        for p, category, u, q in rows
    ]


@router.get("/products")
def listing(db: DB, ctx: Reader):
    return products(db, ctx[1].id)


@router.get("/inventory")
def inventory(db: DB, ctx: Reader):
    bid = ctx[1].id
    return dict(
        products=products(db, bid),
        units=[
            dict(name=u.name, base=u.base, decimals=u.decimals, factor=str(u.factor))
            for u in db.scalars(
                select(Unit).filter_by(business_id=bid).order_by(Unit.name)
            )
        ],
        role=ctx[2],
        business=ctx[1].name,
    )
