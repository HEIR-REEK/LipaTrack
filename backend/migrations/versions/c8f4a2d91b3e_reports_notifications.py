"""reports and notifications

Revision ID: c8f4a2d91b3e
Revises: 2ea8b787da5e
Create Date: 2026-12-14 22:45:00.000000

"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = "c8f4a2d91b3e"
down_revision: Union[str, Sequence[str], None] = "2ea8b787da5e"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    op.create_table(
        "notifications",
        sa.Column("kind", sa.String(), nullable=False),
        sa.Column("title", sa.String(), nullable=False),
        sa.Column("body", sa.String(), nullable=False),
        sa.Column("entity_id", sa.Uuid(), nullable=True),
        sa.Column("dedupe_key", sa.String(), nullable=False),
        sa.Column("read_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("business_id", sa.Uuid(), nullable=False),
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.CheckConstraint(
            "kind IN ('LOW_STOCK','OVERDUE_DEBT','OVERDUE_BORROWING','NEW_REPAYMENT','DAILY_SUMMARY')"
        ),
        sa.ForeignKeyConstraint(
            ["business_id"],
            ["businesses.id"],
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("business_id", "dedupe_key"),
    )
    op.create_index(
        op.f("ix_notifications_business_id"),
        "notifications",
        ["business_id"],
        unique=False,
    )
    op.create_index(
        "ix_notifications_business_read_created",
        "notifications",
        ["business_id", "read_at", "created_at"],
        unique=False,
    )
    op.create_index(
        "ix_sales_business_created",
        "sales",
        ["business_id", "created_at"],
        unique=False,
    )
    op.create_index(
        "ix_debts_business_status_created",
        "debts",
        ["business_id", "status", "created_at"],
        unique=False,
    )
    op.create_index(
        "ix_payments_business_created",
        "payments",
        ["business_id", "created_at"],
        unique=False,
    )
    op.create_index(
        "ix_borrowings_business_due",
        "borrowings",
        ["business_id", "due_date"],
        unique=False,
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_index("ix_borrowings_business_due", table_name="borrowings")
    op.drop_index("ix_payments_business_created", table_name="payments")
    op.drop_index("ix_debts_business_status_created", table_name="debts")
    op.drop_index("ix_sales_business_created", table_name="sales")
    op.drop_index(
        "ix_notifications_business_read_created", table_name="notifications"
    )
    op.drop_index(op.f("ix_notifications_business_id"), table_name="notifications")
    op.drop_table("notifications")
