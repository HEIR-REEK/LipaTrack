"""Generate deduplicated operational notifications for LipaTrack businesses.

Run once:   python -m app.notifications_worker --once
Run loop:   python -m app.notifications_worker --interval 300
"""

from __future__ import annotations

import argparse
from datetime import date, datetime, time, timedelta
from decimal import Decimal, localcontext
import time as time_module
from uuid import UUID
from zoneinfo import ZoneInfo

from sqlalchemy import func, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.orm import Session

from .models import (
    Balance,
    Borrowing,
    Business,
    Customer,
    Debt,
    ItemReturn,
    LendingItem,
    Notification,
    Payment,
    Product,
    Sale,
    Unit,
    engine,
)

NAIROBI = ZoneInfo("Africa/Nairobi")
OVERDUE_DEBT_DAYS = 30


def today_nairobi() -> date:
    return datetime.now(NAIROBI).date()


def day_bounds(target: date) -> tuple[datetime, datetime]:
    start = datetime.combine(target, time.min, tzinfo=NAIROBI)
    return start, start + timedelta(days=1)


def format_ksh(value: Decimal) -> str:
    with localcontext() as ctx:
        ctx.prec = 32
        return f"KSh {format(value.quantize(Decimal('0.01')), ',.2f')}"


def format_qty(value: Decimal) -> str:
    normalized = value.normalize()
    return format(normalized, "f")


def _insert_notification(
    db: Session,
    business_id: UUID,
    kind: str,
    title: str,
    body: str,
    dedupe_key: str,
    entity_id: UUID | None = None,
) -> bool:
    inserted = db.scalar(
        insert(Notification)
        .values(
            business_id=business_id,
            kind=kind,
            title=title,
            body=body,
            entity_id=entity_id,
            dedupe_key=dedupe_key,
        )
        .on_conflict_do_nothing(
            index_elements=[Notification.business_id, Notification.dedupe_key]
        )
        .returning(Notification.id)
    )
    return inserted is not None


def _generate_low_stock(db: Session, bid: UUID, ref_date: date) -> int:
    rows = db.execute(
        select(Product, Balance.quantity, Unit.name)
        .join(Balance, Balance.product_id == Product.id)
        .join(Unit, Unit.id == Product.unit_id)
        .where(
            Product.business_id == bid,
            Balance.business_id == bid,
            Unit.business_id == bid,
            Balance.quantity <= Product.threshold,
        )
        .order_by(Product.name, Product.id)
    )
    created = 0
    for product, qty, unit_name in rows:
        if _insert_notification(
            db,
            bid,
            "LOW_STOCK",
            f"Low stock: {product.name}",
            (
                f"{format_qty(qty)} {unit_name} remaining "
                f"(threshold {format_qty(product.threshold)} {unit_name})."
            ),
            f"low_stock:{product.id}:{ref_date.isoformat()}",
            product.id,
        ):
            created += 1
    return created


def _generate_overdue_debts(db: Session, bid: UUID, ref_date: date) -> int:
    cutoff = datetime.combine(
        ref_date - timedelta(days=OVERDUE_DEBT_DAYS), time.min, tzinfo=NAIROBI
    )
    paid_sq = (
        select(Payment.debt_id, func.sum(Payment.amount).label("paid"))
        .where(Payment.business_id == bid)
        .group_by(Payment.debt_id)
        .subquery()
    )
    rows = db.execute(
        select(Debt, Customer.name, func.coalesce(paid_sq.c.paid, 0))
        .join(Customer, Customer.id == Debt.customer_id)
        .outerjoin(paid_sq, paid_sq.c.debt_id == Debt.id)
        .where(
            Debt.business_id == bid,
            Customer.business_id == bid,
            Debt.status != "PAID",
            Debt.created_at < cutoff,
        )
        .order_by(Debt.created_at, Debt.id)
    )
    created = 0
    with localcontext() as ctx:
        ctx.prec = 32
        for debt, customer_name, paid in rows:
            balance = debt.original_amount - paid
            if balance <= 0:
                continue
            debt_date = debt.created_at.astimezone(NAIROBI).date()
            age_days = (ref_date - debt_date).days
            if _insert_notification(
                db,
                bid,
                "OVERDUE_DEBT",
                f"Overdue debt: {customer_name}",
                f"{format_ksh(balance)} outstanding ({age_days} days old).",
                f"overdue_debt:{debt.id}:{ref_date.isoformat()}",
                debt.id,
            ):
                created += 1
    return created


def _generate_overdue_borrowings(db: Session, bid: UUID, ref_date: date) -> int:
    returned_sq = (
        select(
            ItemReturn.borrowing_id,
            func.sum(ItemReturn.quantity).label("returned"),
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
        )
        .join(Customer, Customer.id == Borrowing.customer_id)
        .join(LendingItem, LendingItem.id == Borrowing.item_id)
        .outerjoin(returned_sq, returned_sq.c.borrowing_id == Borrowing.id)
        .where(
            Borrowing.business_id == bid,
            Customer.business_id == bid,
            LendingItem.business_id == bid,
            Borrowing.due_date < ref_date,
            Borrowing.quantity > func.coalesce(returned_sq.c.returned, 0),
        )
        .order_by(Borrowing.due_date, Borrowing.id)
    )
    created = 0
    for borrowing, customer_name, item_name, returned in rows:
        outstanding = borrowing.quantity - int(returned)
        if outstanding <= 0:
            continue
        if _insert_notification(
            db,
            bid,
            "OVERDUE_BORROWING",
            f"Overdue item: {item_name}",
            (
                f"{customer_name} has {outstanding} unreturned "
                f"(due {borrowing.due_date.isoformat()})."
            ),
            f"overdue_borrowing:{borrowing.id}:{ref_date.isoformat()}",
            borrowing.id,
        ):
            created += 1
    return created


def _generate_daily_summary(db: Session, bid: UUID, ref_date: date) -> int:
    start, end = day_bounds(ref_date)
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
    repayment_total = db.scalar(
        select(func.coalesce(func.sum(Payment.amount), Decimal("0.00"))).where(
            Payment.business_id == bid,
            Payment.created_at >= start,
            Payment.created_at < end,
        )
    )
    with localcontext() as ctx:
        ctx.prec = 32
        total_sales = cash_total + credit_total
    if sales_count == 0 and repayment_total == 0:
        return 0
    body = (
        f"{sales_count} sale{'s' if sales_count != 1 else ''}: "
        f"{format_ksh(total_sales)} total "
        f"({format_ksh(cash_total)} cash, {format_ksh(credit_total)} credit). "
        f"Repayments collected: {format_ksh(repayment_total)}."
    )
    if _insert_notification(
        db,
        bid,
        "DAILY_SUMMARY",
        f"Daily sales summary ({ref_date.isoformat()})",
        body,
        f"daily_summary:{ref_date.isoformat()}",
        None,
    ):
        return 1
    return 0


def generate_for_business(
    db: Session, bid: UUID, ref_date: date | None = None
) -> dict[str, int]:
    """Generate all deduplicated notifications for one business (caller commits)."""
    target = ref_date or today_nairobi()
    counts = {
        "low_stock": _generate_low_stock(db, bid, target),
        "overdue_debts": _generate_overdue_debts(db, bid, target),
        "overdue_borrowings": _generate_overdue_borrowings(db, bid, target),
        "daily_summary": _generate_daily_summary(db, bid, target),
    }
    counts["total"] = sum(counts.values())
    return counts


def run_once(ref_date: date | None = None) -> int:
    total = 0
    with Session(engine) as db:
        business_ids = db.scalars(select(Business.id)).all()
        for bid in business_ids:
            total += generate_for_business(db, bid, ref_date)["total"]
        db.commit()
    return total


def main() -> None:
    parser = argparse.ArgumentParser(description="LipaTrack notifications worker")
    parser.add_argument(
        "--once", action="store_true", help="Run alert generation once and exit"
    )
    parser.add_argument(
        "--interval",
        type=int,
        default=300,
        help="Seconds between runs when running continuously (default: 300)",
    )
    args = parser.parse_args()
    if args.once:
        created = run_once()
        print(f"Notifications generated: {created}")
        return
    interval = max(10, args.interval)
    while True:
        created = run_once()
        print(f"[{datetime.now(NAIROBI).isoformat()}] Notifications generated: {created}")
        time_module.sleep(interval)


if __name__ == "__main__":
    main()
