"""SMS and WhatsApp payment/return reminders with deduplication and audit trail."""

from __future__ import annotations

import base64
import json
import os
from typing import Annotated, Literal
import urllib.error
import urllib.parse
import urllib.request
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError

from .debts import outstanding
from .dependencies import DB, require, write_limit
from .inventory import Input
from .models import (
    Audit,
    Borrowing,
    Customer,
    Debt,
    ItemReturn,
    LendingItem,
    Payment,
    ReminderLog,
)
from .mpesa import normalize_ke_phone
from .notifications_worker import format_ksh, today_nairobi

router = APIRouter(prefix="/api/v1/reminders")
Manager = Annotated[tuple, Depends(require("Owner", "Manager"))]


class ReminderRequest(Input):
    kind: Literal["OVERDUE_DEBT", "OVERDUE_BORROWING"]
    entity_id: UUID
    channel: Literal["SMS", "WHATSAPP"]


def _provider_config() -> dict[str, str]:
    return dict(
        sms_provider=os.environ.get("SMS_PROVIDER", "none").strip().lower(),
        at_username=os.environ.get("AT_USERNAME", "").strip(),
        at_api_key=os.environ.get("AT_API_KEY", "").strip(),
        at_sender_id=os.environ.get("AT_SENDER_ID", "").strip(),
        at_env=os.environ.get("AT_ENV", "sandbox").strip().lower(),
        twilio_account_sid=os.environ.get("TWILIO_ACCOUNT_SID", "").strip(),
        twilio_auth_token=os.environ.get("TWILIO_AUTH_TOKEN", "").strip(),
        twilio_from=os.environ.get("TWILIO_FROM", "").strip(),
        twilio_messaging_service_sid=os.environ.get(
            "TWILIO_MESSAGING_SERVICE_SID", ""
        ).strip(),
        whatsapp_webhook_url=os.environ.get("WHATSAPP_WEBHOOK_URL", "").strip(),
        whatsapp_webhook_token=os.environ.get(
            "WHATSAPP_WEBHOOK_TOKEN", ""
        ).strip(),
        sms_webhook_url=os.environ.get("SMS_WEBHOOK_URL", "").strip(),
        sms_webhook_token=os.environ.get("SMS_WEBHOOK_TOKEN", "").strip(),
    )


def _channel_configured(cfg: dict[str, str], channel: str) -> bool:
    if channel == "SMS":
        if cfg["sms_provider"] == "africastalking":
            return bool(cfg["at_username"] and cfg["at_api_key"])
        if cfg["sms_provider"] == "twilio":
            return bool(
                cfg["twilio_account_sid"]
                and cfg["twilio_auth_token"]
                and (
                    cfg["twilio_from"]
                    or cfg["twilio_messaging_service_sid"]
                )
            )
        if cfg["sms_provider"] == "webhook":
            return bool(cfg["sms_webhook_url"])
        return False
    return bool(cfg["whatsapp_webhook_url"])


def _send_via_provider(
    cfg: dict[str, str], channel: str, recipient: str, message: str
) -> tuple[str, str | None, str | None]:
    """Return (status, provider_ref, error)."""
    if not _channel_configured(cfg, channel):
        return (
            "SKIPPED_UNCONFIGURED",
            None,
            f"{channel} provider is not configured on this server; message not sent.",
        )

    try:
        if channel == "SMS" and cfg["sms_provider"] == "africastalking":
            endpoint = (
                "https://api.africastalking.com/version1/messaging"
                if cfg["at_env"] == "production"
                else "https://api.sandbox.africastalking.com/version1/messaging"
            )
            form: dict[str, str] = {
                "username": cfg["at_username"],
                "to": f"+{recipient}",
                "message": message,
            }
            if cfg["at_sender_id"]:
                form["from"] = cfg["at_sender_id"]
            req = urllib.request.Request(
                endpoint,
                data=urllib.parse.urlencode(form).encode("utf-8"),
                method="POST",
                headers={
                    "Accept": "application/json",
                    "Content-Type": "application/x-www-form-urlencoded",
                    "apiKey": cfg["at_api_key"],
                },
            )
            with urllib.request.urlopen(req, timeout=15) as resp:
                body = json.loads(resp.read().decode("utf-8"))
            recipients = body.get("SMSMessageData", {}).get("Recipients", [])
            if recipients and recipients[0].get("status") in ("Success", "Queued"):
                return "SENT", recipients[0].get("messageId"), None
            return "FAILED", None, str(body)[:240]

        if channel == "SMS" and cfg["sms_provider"] == "twilio":
            account_sid = cfg["twilio_account_sid"]
            endpoint = (
                "https://api.twilio.com/2010-04-01/Accounts/"
                f"{account_sid}/Messages.json"
            )
            form = {"To": f"+{recipient}", "Body": message}
            if cfg["twilio_messaging_service_sid"]:
                form["MessagingServiceSid"] = cfg["twilio_messaging_service_sid"]
            else:
                form["From"] = cfg["twilio_from"]
            credentials = base64.b64encode(
                f"{account_sid}:{cfg['twilio_auth_token']}".encode()
            ).decode("ascii")
            req = urllib.request.Request(
                endpoint,
                data=urllib.parse.urlencode(form).encode("utf-8"),
                method="POST",
                headers={
                    "Authorization": f"Basic {credentials}",
                    "Content-Type": "application/x-www-form-urlencoded",
                    "Accept": "application/json",
                },
            )
            with urllib.request.urlopen(req, timeout=15) as resp:
                body = json.loads(resp.read().decode("utf-8"))
            if body.get("status") in ("queued", "sent", "accepted", "scheduled"):
                return "SENT", body.get("sid"), None
            return "FAILED", None, str(
                body.get("error_message") or body
            )[:240]

        webhook_url = (
            cfg["sms_webhook_url"]
            if channel == "SMS"
            else cfg["whatsapp_webhook_url"]
        )
        token = (
            cfg["sms_webhook_token"]
            if channel == "SMS"
            else cfg["whatsapp_webhook_token"]
        )
        headers = {"Content-Type": "application/json", "Accept": "application/json"}
        if token:
            headers["Authorization"] = f"Bearer {token}"
        req = urllib.request.Request(
            webhook_url,
            data=json.dumps(
                {"channel": channel, "to": f"+{recipient}", "message": message}
            ).encode("utf-8"),
            method="POST",
            headers=headers,
        )
        with urllib.request.urlopen(req, timeout=15) as resp:
            raw = resp.read().decode("utf-8")
            parsed = json.loads(raw) if raw else {}
        return "SENT", str(parsed.get("id", "")) or None, None
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", "replace")[:240]
        return "FAILED", None, detail or str(exc)[:240]
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        return "FAILED", None, str(exc)[:240]


def _serialize(row: ReminderLog, customer_name: str = "") -> dict:
    return dict(
        id=row.id,
        customer_id=row.customer_id,
        customer_name=customer_name,
        channel=row.channel,
        kind=row.kind,
        entity_id=row.entity_id,
        recipient=row.recipient,
        message=row.message,
        status=row.status,
        provider_ref=row.provider_ref,
        error=row.error,
        created_at=row.created_at,
    )


@router.get("/status")
def reminder_status(ctx: Manager):
    cfg = _provider_config()
    return dict(
        sms=_channel_configured(cfg, "SMS"),
        whatsapp=_channel_configured(cfg, "WHATSAPP"),
    )


@router.get("")
def list_reminders(db: DB, ctx: Manager):
    bid = ctx[1].id
    rows = db.execute(
        select(ReminderLog, Customer.name)
        .join(Customer, Customer.id == ReminderLog.customer_id)
        .where(ReminderLog.business_id == bid, Customer.business_id == bid)
        .order_by(ReminderLog.created_at.desc(), ReminderLog.id.desc())
        .limit(100)
    ).all()
    return [_serialize(r, name) for r, name in rows]


@router.post("/send", status_code=201, dependencies=[Depends(write_limit)])
def send_reminder(data: ReminderRequest, db: DB, ctx: Manager):
    user, business, _ = ctx
    bid = business.id
    today = today_nairobi()

    if data.kind == "OVERDUE_DEBT":
        row = db.execute(
            select(Debt, Customer)
            .join(Customer, Customer.id == Debt.customer_id)
            .where(
                Debt.id == data.entity_id,
                Debt.business_id == bid,
                Customer.business_id == bid,
            )
        ).first()
        if not row:
            raise HTTPException(404, "Debt not found")
        debt, customer = row
        paid = db.scalar(
            select(func.coalesce(func.sum(Payment.amount), 0)).filter_by(
                business_id=bid, debt_id=debt.id
            )
        )
        balance = outstanding(debt, paid)
        if debt.status == "PAID" or balance <= 0:
            raise HTTPException(422, "This debt is already paid")
        message = (
            f"Hello {customer.name}, friendly reminder from {business.name}: "
            f"you have an outstanding balance of {format_ksh(balance)}. "
            "Please contact us to arrange repayment. Thank you."
        )
    else:
        row = db.execute(
            select(Borrowing, Customer, LendingItem.name)
            .join(Customer, Customer.id == Borrowing.customer_id)
            .join(LendingItem, LendingItem.id == Borrowing.item_id)
            .where(
                Borrowing.id == data.entity_id,
                Borrowing.business_id == bid,
                Customer.business_id == bid,
                LendingItem.business_id == bid,
            )
        ).first()
        if not row:
            raise HTTPException(404, "Borrowing not found")
        borrowing, customer, item_name = row
        returned = db.scalar(
            select(func.coalesce(func.sum(ItemReturn.quantity), 0)).filter_by(
                business_id=bid, borrowing_id=borrowing.id
            )
        )
        remaining = int(borrowing.quantity) - int(returned)
        if remaining <= 0:
            raise HTTPException(422, "All items have already been returned")
        message = (
            f"Hello {customer.name}, friendly reminder from {business.name}: "
            f"{remaining} x {item_name} was due on {borrowing.due_date.isoformat()}. "
            "Please arrange return when convenient. Thank you."
        )

    if not customer.phone:
        raise HTTPException(422, "Customer has no phone number saved")
    recipient = normalize_ke_phone(customer.phone)
    dedupe_key = f"{data.kind}:{data.entity_id}:{data.channel}:{today.isoformat()}"

    existing = db.scalar(
        select(ReminderLog).filter_by(business_id=bid, dedupe_key=dedupe_key)
    )
    if existing:
        raise HTTPException(
            409, f"{data.channel} reminder already recorded for this item today"
        )

    cfg = _provider_config()
    status, provider_ref, error = _send_via_provider(
        cfg, data.channel, recipient, message
    )

    log = ReminderLog(
        id=uuid4(),
        business_id=bid,
        customer_id=customer.id,
        user_id=user.id,
        channel=data.channel,
        kind=data.kind,
        entity_id=data.entity_id,
        recipient=recipient,
        message=message,
        status=status,
        provider_ref=provider_ref,
        error=error,
        dedupe_key=dedupe_key,
    )
    db.add(log)
    db.add(
        Audit(
            business_id=bid,
            user_id=user.id,
            action=f"reminder.{status.lower()}:{data.channel}:{data.kind}:{data.entity_id}",
        )
    )
    try:
        db.commit()
    except IntegrityError as exc:
        raise HTTPException(
            409, f"{data.channel} reminder already recorded for this item today"
        ) from exc
    db.refresh(log)
    return _serialize(log, customer.name)
