from datetime import date, datetime, time, timedelta
from decimal import Decimal, ROUND_HALF_UP, localcontext
from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from .dependencies import DB, current, require, write_limit
from .models import (
    Balance,
    Borrowing,
    Category,
    Customer,
    Debt,
    ItemReturn,
    LendingItem,
    Notification,
    Payment,
    Product,
    Sale,
    Unit,
)
from .notifications_worker import (
    NAIROBI,
    OVERDUE_DEBT_DAYS,
    day_bounds,
    generate_for_business,
    today_nairobi,
)

router = APIRouter(prefix="/api/v1")

Reader = Annotated[tuple, Depends(current)]
Manager = Annotated[tuple, Depends(require("Owner", "Manager"))]
InventoryViewer = Annotated[
    tuple, Depends(require("Owner", "Manager", "Storekeeper"))
]

ALLOWED_NOTIFICATION_KINDS: dict[str, tuple[str, ...]] = {
    "Owner": (
        "LOW_STOCK",
        "OVERDUE_DEBT",
        "OVERDUE_BORROWING",
        "NEW_REPAYMENT",
        "DAILY_SUMMARY",
    ),
    "Manager": (
        "LOW_STOCK",
        "OVERDUE_DEBT",
        "OVERDUE_BORROWING",
        "NEW_REPAYMENT",
        "DAILY_SUMMARY",
    ),
    "Cashier": ("OVERDUE_DEBT", "OVERDUE_BORROWING", "NEW_REPAYMENT"),
    "Storekeeper": ("LOW_STOCK",),
}


def money_str(value: Decimal) -> str:
    with localcontext() as ctx:
        ctx.prec = 40
        return format(value.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP), ".2f")


def _date_range(start: date | None, end: date | None) -> tuple[date, date]:
    today = today_nairobi()
    end_date = end or today
    start_date = start or (end_date - timedelta(days=29))
    if end_date < start_date:
        raise HTTPException(422, "End date cannot be before start date")
    if (end_date - start_date).days > 3660:
        raise HTTPException(422, "Date range cannot exceed 10 years")
    return start_date, end_date


def _low_stock_products(db: Session, bid: UUID, limit: int | None = None) -> tuple[int, list[dict]]:
    base = (
        select(Product, Category.name, Unit.name, Balance.quantity)
        .join(Category, Category.id == Product.category_id)
        .join(Unit, Unit.id == Product.unit_id)
        .join(Balance, Balance.product_id == Product.id)
        .where(
            Product.business_id == bid,
            Category.business_id == bid,
            Unit.business_id == bid,
            Balance.business_id == bid,
            Balance.quantity <= Product.threshold,
        )
        .order_by((Balance.quantity - Product.threshold), Product.name, Product.id)
    )
    count = (
        db.scalar(
            select(func.count(Product.id))
            .join(Balance, Balance.product_id == Product.id)
            .where(
                Product.business_id == bid,
                Balance.business_id == bid,
                Balance.quantity <= Product.threshold,
            )
        )
        or 0
    )
    q = base.limit(limit) if limit is not None else base
    items = [
        dict(
            id=p.id,
            name=p.name,
            category=category,
            quantity=str(qty),
            threshold=str(p.threshold),
            unit=unit,
        )
        for p, category, unit, qty in db.execute(q)
    ]
    return int(count), items


def _unreturned_borrowings(db: Session, bid: UUID, today: date) -> list[dict]:
    returned_sq = (
        select(
            ItemReturn.borrowing_id,
            func.sum(ItemReturn.quantity).label("returned"),
            func.coalesce(
                func.sum(ItemReturn.quantity).filter(ItemReturn.condition == "GOOD"),
                0,
            ).label("good"),
            func.coalesce(
                func.sum(ItemReturn.quantity).filter(
                    ItemReturn.condition == "DAMAGED"
                ),
                0,
            ).label("damaged"),
            func.coalesce(
                func.sum(ItemReturn.quantity).filter(
                    ItemReturn.condition == "MISSING"
                ),
                0,
            ).label("missing"),
        )
        .where(ItemReturn.business_id == bid)
        .group_by(ItemReturn.borrowing_id)
        .subquery()
    )
    rows = db.execute(
        select(
            Borrowing,
            Customer.name,
            LendingItem.name,
            func.coalesce(returned_sq.c.returned, 0),
            func.coalesce(returned_sq.c.good, 0),
            func.coalesce(returned_sq.c.damaged, 0),
            func.coalesce(returned_sq.c.missing, 0),
        )
        .join(Customer, Customer.id == Borrowing.customer_id)
        .join(LendingItem, LendingItem.id == Borrowing.item_id)
        .outerjoin(returned_sq, returned_sq.c.borrowing_id == Borrowing.id)
        .where(
            Borrowing.business_id == bid,
            Customer.business_id == bid,
            LendingItem.business_id == bid,
            Borrowing.quantity > func.coalesce(returned_sq.c.returned, 0),
        )
        .order_by(Borrowing.due_date, Borrowing.created_at, Borrowing.id)
    )
    result = []
    for b, customer_name, item_name, returned, good, damaged, missing in rows:
        outstanding = int(b.quantity) - int(returned)
        if outstanding <= 0:
            continue
        overdue = b.due_date < today
        days_overdue = (today - b.due_date).days if overdue else 0
        result.append(
            dict(
                id=b.id,
                customer_id=b.customer_id,
                customer_name=customer_name,
                item_id=b.item_id,
                item_name=item_name,
                quantity=b.quantity,
                returned_good=int(good),
                returned_damaged=int(damaged),
                returned_missing=int(missing),
                outstanding=outstanding,
                borrowed_on=b.borrowed_on.isoformat(),
                due_date=b.due_date.isoformat(),
                overdue=overdue,
                days_overdue=days_overdue,
                status="OVERDUE"
                if overdue
                else ("PARTIALLY_RETURNED" if returned else "OUT"),
            )
        )
    return result


def _debt_rows(db: Session, bid: UUID, today: date) -> list[dict]:
    cutoff = datetime.combine(
        today - timedelta(days=OVERDUE_DEBT_DAYS), time.min, tzinfo=NAIROBI
    )
    paid_sq = (
        select(Payment.debt_id, func.sum(Payment.amount).label("paid"))
        .where(Payment.business_id == bid)
        .group_by(Payment.debt_id)
        .subquery()
    )
    rows = db.execute(
        select(Debt, Customer.name, func.coalesce(paid_sq.c.paid, Decimal("0.00")))
        .join(Customer, Customer.id == Debt.customer_id)
        .outerjoin(paid_sq, paid_sq.c.debt_id == Debt.id)
        .where(Debt.business_id == bid, Customer.business_id == bid)
        .order_by(Debt.created_at.desc(), Debt.id)
    )
    result = []
    with localcontext() as ctx:
        ctx.prec = 40
        for debt, customer_name, paid in rows:
            balance = debt.original_amount - paid
            debt_date = debt.created_at.astimezone(NAIROBI).date()
            age_days = max(0, (today - debt_date).days)
            overdue = debt.status != "PAID" and balance > 0 and debt.created_at < cutoff
            result.append(
                dict(
                    id=debt.id,
                    sale_id=debt.sale_id,
                    customer_id=debt.customer_id,
                    customer_name=customer_name,
                    created_at=debt.created_at,
                    original_amount=money_str(debt.original_amount),
                    amount_paid=money_str(paid),
                    balance=money_str(balance),
                    status=debt.status,
                    age_days=age_days,
                    overdue=overdue,
                    _original=debt.original_amount,
                    _paid=paid,
                    _balance=balance,
                )
            )
    return result


@router.get("/dashboard")
def dashboard(db: DB, ctx: Reader):
    _, business, role = ctx
    bid = business.id
    today = today_nairobi()
    allowed_kinds = ALLOWED_NOTIFICATION_KINDS[role]

    low_stock_count, low_stock_products = _low_stock_products(db, bid, limit=10)
    unread_notifications = (
        db.scalar(
            select(func.count(Notification.id)).where(
                Notification.business_id == bid,
                Notification.read_at.is_(None),
                Notification.kind.in_(allowed_kinds),
            )
        )
        or 0
    )

    payload: dict = dict(
        date=today.isoformat(),
        business=business.name,
        role=role,
        low_stock_count=low_stock_count,
        low_stock_products=low_stock_products,
        unread_notifications=int(unread_notifications),
    )

    if role == "Storekeeper":
        return payload

    start, end = day_bounds(today)
    sales_count, cash_total, credit_total = db.execute(
        select(
            func.count(Sale.id),
            func.coalesce(
                func.sum(Sale.total).filter(Sale.sale_type == "CASH"),
                Decimal("0.00"),
            ),
            func.coalesce(
                func.sum(Sale.total).filter(Sale.sale_type == "CREDIT"),
                Decimal("0.00"),
            ),
        ).where(
            Sale.business_id == bid,
            Sale.created_at >= start,
            Sale.created_at < end,
        )
    ).one()
    with localcontext() as c:
        c.prec = 40
        sales_total = cash_total + credit_total

    debt_rows = _debt_rows(db, bid, today)
    open_debts = [d for d in debt_rows if d["status"] != "PAID" and d["_balance"] > 0]
    overdue_debts = [d for d in open_debts if d["overdue"]]
    with localcontext() as c:
        c.prec = 40
        outstanding_total = sum((d["_balance"] for d in open_debts), Decimal("0.00"))

    total_customers = (
        db.scalar(select(func.count(Customer.id)).where(Customer.business_id == bid))
        or 0
    )

    unreturned = _unreturned_borrowings(db, bid, today)
    overdue_borrowings = [b for b in unreturned if b["overdue"]]

    recent_sales = db.scalars(
        select(Sale)
        .where(Sale.business_id == bid)
        .order_by(Sale.created_at.desc(), Sale.id.desc())
        .limit(10)
    ).all()

    payload.update(
        sales_today=dict(
            count=int(sales_count),
            total=money_str(sales_total),
            cash=money_str(cash_total),
            credit=money_str(credit_total),
        ),
        outstanding_debts=dict(
            total=money_str(outstanding_total),
            count=len(open_debts),
            overdue_count=len(overdue_debts),
        ),
        total_customers=int(total_customers),
        overdue_borrowings_count=len(overdue_borrowings),
        overdue_borrowings=overdue_borrowings[:10],
        recent_transactions=[
            dict(
                id=s.id,
                customer_id=s.customer_id,
                customer_name=s.customer_name,
                sale_type=s.sale_type,
                total=money_str(s.total),
                discount=money_str(s.discount),
                created_at=s.created_at,
            )
            for s in recent_sales
        ],
    )
    return payload


@router.get("/reports/sales")
def sales_report(
    db: DB,
    ctx: Manager,
    period: Literal["daily", "weekly", "monthly"] = "daily",
    start: date | None = None,
    end: date | None = None,
):
    bid = ctx[1].id
    start_date, end_date = _date_range(start, end)
    start_dt, _ = day_bounds(start_date)
    _, end_dt = day_bounds(end_date)

    unit_name = {"daily": "day", "weekly": "week", "monthly": "month"}[period]
    bucket_expr = func.date_trunc(
        unit_name, func.timezone("Africa/Nairobi", Sale.created_at)
    )
    rows = db.execute(
        select(
            bucket_expr.label("bucket"),
            func.count(Sale.id),
            func.coalesce(func.sum(Sale.total), Decimal("0.00")),
            func.coalesce(
                func.sum(Sale.total).filter(Sale.sale_type == "CASH"),
                Decimal("0.00"),
            ),
            func.coalesce(
                func.sum(Sale.total).filter(Sale.sale_type == "CREDIT"),
                Decimal("0.00"),
            ),
            func.coalesce(func.sum(Sale.discount), Decimal("0.00")),
        )
        .where(
            Sale.business_id == bid,
            Sale.created_at >= start_dt,
            Sale.created_at < end_dt,
        )
        .group_by(bucket_expr)
        .order_by(bucket_expr)
    ).all()

    buckets = []
    total_count = 0
    total_sales = Decimal("0.00")
    total_cash = Decimal("0.00")
    total_credit = Decimal("0.00")
    total_discount = Decimal("0.00")
    with localcontext() as c:
        c.prec = 40
        for bucket, count, total, cash, credit, discount in rows:
            label = (
                bucket.date().isoformat()[:7]
                if period == "monthly"
                else bucket.date().isoformat()
            )
            buckets.append(
                dict(
                    period=label,
                    sales_count=int(count),
                    total=money_str(total),
                    cash=money_str(cash),
                    credit=money_str(credit),
                    discount=money_str(discount),
                )
            )
            total_count += int(count)
            total_sales += total
            total_cash += cash
            total_credit += credit
            total_discount += discount

    return dict(
        period=period,
        start=start_date.isoformat(),
        end=end_date.isoformat(),
        timezone="Africa/Nairobi",
        totals=dict(
            sales_count=total_count,
            total=money_str(total_sales),
            cash=money_str(total_cash),
            credit=money_str(total_credit),
            discount=money_str(total_discount),
        ),
        buckets=buckets,
    )


@router.get("/reports/debts")
def debts_report(
    db: DB,
    ctx: Manager,
    status: Literal["UNPAID", "PARTIALLY_PAID", "PAID"] | None = None,
    overdue_only: bool = False,
):
    bid = ctx[1].id
    today = today_nairobi()
    all_rows = _debt_rows(db, bid, today)

    by_status = {
        s: {"count": 0, "outstanding": Decimal("0.00")}
        for s in ("UNPAID", "PARTIALLY_PAID", "PAID")
    }
    total_original = Decimal("0.00")
    total_paid = Decimal("0.00")
    total_outstanding = Decimal("0.00")
    overdue_count = 0
    overdue_amount = Decimal("0.00")
    with localcontext() as c:
        c.prec = 40
        for row in all_rows:
            by_status[row["status"]]["count"] += 1
            by_status[row["status"]]["outstanding"] += row["_balance"]
            total_original += row["_original"]
            total_paid += row["_paid"]
            total_outstanding += row["_balance"]
            if row["overdue"]:
                overdue_count += 1
                overdue_amount += row["_balance"]

    filtered = [
        {k: v for k, v in row.items() if not k.startswith("_")}
        for row in all_rows
        if (not status or row["status"] == status)
        and (not overdue_only or row["overdue"])
    ]
    return dict(
        overdue_days=OVERDUE_DEBT_DAYS,
        totals=dict(
            count=len(all_rows),
            original_amount=money_str(total_original),
            amount_paid=money_str(total_paid),
            outstanding=money_str(total_outstanding),
            overdue_count=overdue_count,
            overdue_amount=money_str(overdue_amount),
        ),
        by_status={
            k: dict(count=v["count"], outstanding=money_str(v["outstanding"]))
            for k, v in by_status.items()
        },
        debts=filtered,
    )


@router.get("/reports/inventory")
def inventory_report(
    db: DB,
    ctx: InventoryViewer,
    low_stock_only: bool = False,
):
    bid = ctx[1].id
    q = (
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
    rows = db.execute(q).all()
    products = []
    total_cost = Decimal("0.00")
    total_retail = Decimal("0.00")
    low_count = 0
    with localcontext() as c:
        c.prec = 40
        for p, category, unit, qty in rows:
            is_low = qty <= p.threshold
            if is_low:
                low_count += 1
            cost_val = (qty * p.cost).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
            retail_val = (qty * p.price).quantize(
                Decimal("0.01"), rounding=ROUND_HALF_UP
            )
            total_cost += cost_val
            total_retail += retail_val
            if low_stock_only and not is_low:
                continue
            products.append(
                dict(
                    id=p.id,
                    name=p.name,
                    category=category,
                    code=p.code,
                    unit=unit,
                    quantity=str(qty),
                    threshold=str(p.threshold),
                    cost=money_str(p.cost),
                    price=money_str(p.price),
                    cost_value=money_str(cost_val),
                    retail_value=money_str(retail_val),
                    low=is_low,
                )
            )
    return dict(
        totals=dict(
            product_count=len(rows),
            low_stock_count=low_count,
            cost_value=money_str(total_cost),
            retail_value=money_str(total_retail),
        ),
        products=products,
    )


@router.get("/reports/borrowings")
def borrowings_report(db: DB, ctx: Manager):
    bid = ctx[1].id
    today = today_nairobi()
    items = _unreturned_borrowings(db, bid, today)
    overdue = [b for b in items if b["overdue"]]
    return dict(
        date=today.isoformat(),
        totals=dict(
            active_loans=len(items),
            overdue_loans=len(overdue),
            total_outstanding_units=sum(b["outstanding"] for b in items),
            overdue_units=sum(b["outstanding"] for b in overdue),
        ),
        borrowings=items,
    )


@router.get("/reports/repayments")
def repayments_report(
    db: DB,
    ctx: Manager,
    start: date | None = None,
    end: date | None = None,
    customer_id: UUID | None = None,
):
    bid = ctx[1].id
    start_date, end_date = _date_range(start, end)
    start_dt, _ = day_bounds(start_date)
    _, end_dt = day_bounds(end_date)

    q = (
        select(Payment, Debt.id, Customer.id, Customer.name)
        .join(Debt, Debt.id == Payment.debt_id)
        .join(Customer, Customer.id == Debt.customer_id)
        .where(
            Payment.business_id == bid,
            Debt.business_id == bid,
            Customer.business_id == bid,
            Payment.created_at >= start_dt,
            Payment.created_at < end_dt,
        )
        .order_by(Payment.created_at.desc(), Payment.id.desc())
    )
    if customer_id:
        q = q.where(Customer.id == customer_id)

    rows = db.execute(q).all()
    total = Decimal("0.00")
    cash = Decimal("0.00")
    mpesa = Decimal("0.00")
    items = []
    with localcontext() as c:
        c.prec = 40
        for payment, debt_id, cid, customer_name in rows:
            total += payment.amount
            if payment.method == "CASH":
                cash += payment.amount
            else:
                mpesa += payment.amount
            items.append(
                dict(
                    id=payment.id,
                    debt_id=debt_id,
                    customer_id=cid,
                    customer_name=customer_name,
                    amount=money_str(payment.amount),
                    method=payment.method,
                    reference=payment.reference,
                    verification=payment.verification,
                    created_at=payment.created_at,
                )
            )
    return dict(
        start=start_date.isoformat(),
        end=end_date.isoformat(),
        timezone="Africa/Nairobi",
        totals=dict(
            count=len(items),
            total=money_str(total),
            cash=money_str(cash),
            mpesa=money_str(mpesa),
        ),
        repayments=items,
    )


@router.get("/notifications")
def list_notifications(db: DB, ctx: Reader, unread_only: bool = False):
    _, business, role = ctx
    bid = business.id
    allowed_kinds = ALLOWED_NOTIFICATION_KINDS[role]

    unread_count = (
        db.scalar(
            select(func.count(Notification.id)).where(
                Notification.business_id == bid,
                Notification.read_at.is_(None),
                Notification.kind.in_(allowed_kinds),
            )
        )
        or 0
    )
    q = (
        select(Notification)
        .where(
            Notification.business_id == bid,
            Notification.kind.in_(allowed_kinds),
        )
        .order_by(Notification.created_at.desc(), Notification.id.desc())
        .limit(100)
    )
    if unread_only:
        q = q.where(Notification.read_at.is_(None))
    rows = db.scalars(q).all()
    return dict(
        unread_count=int(unread_count),
        notifications=[
            dict(
                id=n.id,
                kind=n.kind,
                title=n.title,
                body=n.body,
                entity_id=n.entity_id,
                read_at=n.read_at,
                created_at=n.created_at,
            )
            for n in rows
        ],
    )


@router.post("/notifications/refresh", dependencies=[Depends(write_limit)])
def refresh_notifications(db: DB, ctx: Reader):
    _, business, role = ctx
    counts = generate_for_business(db, business.id)
    db.commit()
    if role in ("Owner", "Manager"):
        return counts
    return {"ok": True}


@router.post("/notifications/read-all")
def mark_all_read(db: DB, ctx: Reader):
    _, business, role = ctx
    bid = business.id
    allowed_kinds = ALLOWED_NOTIFICATION_KINDS[role]
    rows = db.scalars(
        select(Notification).where(
            Notification.business_id == bid,
            Notification.read_at.is_(None),
            Notification.kind.in_(allowed_kinds),
        )
    ).all()
    now = func.clock_timestamp()
    for n in rows:
        n.read_at = now
    db.commit()
    return {"updated": len(rows)}


@router.post("/notifications/{nid}/read")
def mark_read(nid: UUID, db: DB, ctx: Reader):
    _, business, role = ctx
    bid = business.id
    allowed_kinds = ALLOWED_NOTIFICATION_KINDS[role]
    notification = db.scalar(
        select(Notification).where(
            Notification.id == nid,
            Notification.business_id == bid,
            Notification.kind.in_(allowed_kinds),
        )
    )
    if not notification:
        raise HTTPException(404, "Notification not found")
    if notification.read_at is None:
        notification.read_at = func.clock_timestamp()
        db.commit()
        db.refresh(notification)
    return dict(
        id=notification.id,
        kind=notification.kind,
        read_at=notification.read_at,
    )
