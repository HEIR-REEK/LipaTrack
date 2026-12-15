"""phase 8 integrations

Revision ID: d4b7e1c90a2f
Revises: c8f4a2d91b3e
Create Date: 2026-12-14 23:00:00.000000

"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = "d4b7e1c90a2f"
down_revision: Union[str, Sequence[str], None] = "c8f4a2d91b3e"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    op.create_table(
        "mpesa_requests",
        sa.Column("debt_id", sa.Uuid(), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("phone", sa.String(), nullable=False),
        sa.Column("amount", sa.Numeric(precision=30, scale=2), nullable=False),
        sa.Column("request_key", sa.String(), nullable=False),
        sa.Column("merchant_request_id", sa.String(), nullable=True),
        sa.Column("checkout_request_id", sa.String(), nullable=True),
        sa.Column("mpesa_receipt", sa.String(), nullable=True),
        sa.Column("status", sa.String(), nullable=False),
        sa.Column("result_code", sa.Integer(), nullable=True),
        sa.Column("result_desc", sa.String(), nullable=True),
        sa.Column("payment_id", sa.Uuid(), nullable=True),
        sa.Column("callback_received_at", sa.DateTime(timezone=True), nullable=True),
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
        sa.CheckConstraint("amount > 0"),
        sa.CheckConstraint(
            "status IN ('PENDING','CONFIRMED','FAILED','CANCELLED','RECONCILE_REQUIRED')"
        ),
        sa.ForeignKeyConstraint(["business_id"], ["businesses.id"]),
        sa.ForeignKeyConstraint(["debt_id"], ["debts.id"]),
        sa.ForeignKeyConstraint(["payment_id"], ["payments.id"]),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"]),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("business_id", "request_key"),
        sa.UniqueConstraint("checkout_request_id"),
        sa.UniqueConstraint("mpesa_receipt"),
        sa.UniqueConstraint("payment_id"),
    )
    op.create_index(
        op.f("ix_mpesa_requests_business_id"),
        "mpesa_requests",
        ["business_id"],
        unique=False,
    )
    op.create_index(
        op.f("ix_mpesa_requests_debt_id"),
        "mpesa_requests",
        ["debt_id"],
        unique=False,
    )
    op.create_index(
        "ix_mpesa_requests_business_created",
        "mpesa_requests",
        ["business_id", "created_at"],
        unique=False,
    )

    op.create_table(
        "reminder_logs",
        sa.Column("customer_id", sa.Uuid(), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("channel", sa.String(), nullable=False),
        sa.Column("kind", sa.String(), nullable=False),
        sa.Column("entity_id", sa.Uuid(), nullable=False),
        sa.Column("recipient", sa.String(), nullable=False),
        sa.Column("message", sa.String(), nullable=False),
        sa.Column("status", sa.String(), nullable=False),
        sa.Column("provider_ref", sa.String(), nullable=True),
        sa.Column("error", sa.String(), nullable=True),
        sa.Column("dedupe_key", sa.String(), nullable=False),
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
        sa.CheckConstraint("channel IN ('SMS','WHATSAPP')"),
        sa.CheckConstraint("kind IN ('OVERDUE_DEBT','OVERDUE_BORROWING')"),
        sa.CheckConstraint("status IN ('SENT','FAILED','SKIPPED_UNCONFIGURED')"),
        sa.ForeignKeyConstraint(["business_id"], ["businesses.id"]),
        sa.ForeignKeyConstraint(["customer_id"], ["customers.id"]),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"]),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("business_id", "dedupe_key"),
    )
    op.create_index(
        op.f("ix_reminder_logs_business_id"),
        "reminder_logs",
        ["business_id"],
        unique=False,
    )
    op.create_index(
        op.f("ix_reminder_logs_customer_id"),
        "reminder_logs",
        ["customer_id"],
        unique=False,
    )
    op.create_index(
        "ix_reminder_logs_business_created",
        "reminder_logs",
        ["business_id", "created_at"],
        unique=False,
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_index("ix_reminder_logs_business_created", table_name="reminder_logs")
    op.drop_index(op.f("ix_reminder_logs_customer_id"), table_name="reminder_logs")
    op.drop_index(op.f("ix_reminder_logs_business_id"), table_name="reminder_logs")
    op.drop_table("reminder_logs")

    op.drop_index("ix_mpesa_requests_business_created", table_name="mpesa_requests")
    op.drop_index(op.f("ix_mpesa_requests_debt_id"), table_name="mpesa_requests")
    op.drop_index(op.f("ix_mpesa_requests_business_id"), table_name="mpesa_requests")
    op.drop_table("mpesa_requests")
