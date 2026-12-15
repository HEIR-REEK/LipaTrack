"""M-Pesa Daraja STK Push integration with strict verification and idempotent callbacks."""

from __future__ import annotations

import base64
from datetime import datetime
from decimal import Decimal, InvalidOperation
import hmac
import json
import os
import re
from typing import Annotated
import urllib.error
import urllib.parse
import urllib.request
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request
from pydantic import Field
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from .debts import outstanding
from .dependencies import DB, write_limit
from .inventory import Input
from .models import Audit, Customer, Debt, MpesaRequest, Notification, Payment
from .notifications_worker import NAIROBI, format_ksh
from .sales import Staff

router = APIRouter(prefix="/api/v1")

PHONE_RE = re.compile(r"^254(7|1)\d{8}$")


def normalize_ke_phone(raw: str) -> str:
    digits = re.sub(r"[\s\-+()]", "", raw or "")
    if digits.startswith("0") and len(digits) == 10:
        digits = "254" + digits[1:]
    if not PHONE_RE.match(digits):
        raise HTTPException(
            422, "Enter a valid Kenyan phone number (e.g. 0712345678)"
        )
    return digits


def _daraja_config() -> dict[str, str]:
    env = os.environ.get("MPESA_ENV", "sandbox").strip().lower()
    base = (
        "https://api.safaricom.co.ke"
        if env == "production"
        else "https://sandbox.safaricom.co.ke"
    )
    return dict(
        env=env,
        base=base,
        consumer_key=os.environ.get("MPESA_CONSUMER_KEY", "").strip(),
        consumer_secret=os.environ.get("MPESA_CONSUMER_SECRET", "").strip(),
        shortcode=os.environ.get("MPESA_SHORTCODE", "").strip(),
        passkey=os.environ.get("MPESA_PASSKEY", "").strip(),
        callback_url=os.environ.get("MPESA_CALLBACK_URL", "").strip(),
        callback_token=os.environ.get("MPESA_CALLBACK_TOKEN", "").strip(),
        verify_query=os.environ.get("MPESA_VERIFY_QUERY", "true").strip().lower(),
    )


def _is_configured(cfg: dict[str, str]) -> bool:
    required = (
        "consumer_key",
        "consumer_secret",
        "shortcode",
        "passkey",
        "callback_url",
        "callback_token",
    )
    return all(cfg[k] for k in required)


def _daraja_password(shortcode: str, passkey: str, timestamp: str) -> str:
    return base64.b64encode(f"{shortcode}{passkey}{timestamp}".encode()).decode("ascii")


def _http_json(
    url: str,
    headers: dict[str, str],
    payload: dict | None = None,
    timeout: int = 15,
) -> dict:
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    method = "POST" if payload is not None else "GET"
    req = urllib.request.Request(
        url,
        data=data,
        method=method,
        headers={"Accept": "application/json", **headers},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        raise HTTPException(502, "Could not reach M-Pesa provider") from exc


def _oauth_token(cfg: dict[str, str]) -> str:
    basic = base64.b64encode(
        f"{cfg['consumer_key']}:{cfg['consumer_secret']}".encode()
    ).decode("ascii")
    res = _http_json(
        f"{cfg['base']}/oauth/v1/generate?grant_type=client_credentials",
        headers={"Authorization": f"Basic {basic}"},
    )
    token = res.get("access_token")
    if not token:
        raise HTTPException(502, "M-Pesa authentication failed")
    return token


def _callback_url(cfg: dict[str, str]) -> str:
    token = urllib.parse.quote(cfg["callback_token"], safe="")
    return f"{cfg['callback_url']}?token={token}"


def _initiate_stk_push(
    cfg: dict[str, str], phone: str, amount: Decimal, ref: str, desc: str
) -> dict:
    token = _oauth_token(cfg)
    timestamp = datetime.now(NAIROBI).strftime("%Y%m%d%H%M%S")
    # Daraja STK Push expects whole Kenyan Shillings.
    if amount != amount.to_integral_value():
        raise HTTPException(422, "M-Pesa STK Push requires whole KSh amounts")
    callback = _callback_url(cfg)
    payload = dict(
        BusinessShortCode=cfg["shortcode"],
        Password=_daraja_password(cfg["shortcode"], cfg["passkey"], timestamp),
        Timestamp=timestamp,
        TransactionType="CustomerPayBillOnline",
        Amount=int(amount),
        PartyA=phone,
        PartyB=cfg["shortcode"],
        PhoneNumber=phone,
        CallBackURL=callback,
        AccountReference=ref[:12],
        TransactionDesc=desc[:13],
    )
    return _http_json(
        f"{cfg['base']}/mpesa/stkpush/v1/processrequest",
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
        },
        payload=payload,
    )


def _query_stk_status(cfg: dict[str, str], checkout_request_id: str) -> dict:
    token = _oauth_token(cfg)
    timestamp = datetime.now(NAIROBI).strftime("%Y%m%d%H%M%S")
    payload = dict(
        BusinessShortCode=cfg["shortcode"],
        Password=_daraja_password(cfg["shortcode"], cfg["passkey"], timestamp),
        Timestamp=timestamp,
        CheckoutRequestID=checkout_request_id,
    )
    return _http_json(
        f"{cfg['base']}/mpesa/stkpushquery/v1/query",
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
        },
        payload=payload,
    )


def _serialize(req: MpesaRequest) -> dict:
    return dict(
        id=req.id,
        debt_id=req.debt_id,
        phone=req.phone,
        amount=format(req.amount, ".2f"),
        checkout_request_id=req.checkout_request_id,
        mpesa_receipt=req.mpesa_receipt,
        status=req.status,
        result_code=req.result_code,
        result_desc=req.result_desc,
        payment_id=req.payment_id,
        created_at=req.created_at,
        callback_received_at=req.callback_received_at,
    )


class StkRequest(Input):
    phone: str = Field(min_length=9, max_length=20)
    amount: Decimal = Field(gt=0, max_digits=30, decimal_places=2)


@router.get("/mpesa/status")
def mpesa_status(ctx: Staff):
    cfg = _daraja_config()
    return dict(configured=_is_configured(cfg), environment=cfg["env"])


@router.get("/debts/{did}/mpesa-requests")
def list_mpesa_requests(did: UUID, db: DB, ctx: Staff):
    bid = ctx[1].id
    debt = db.scalar(select(Debt).filter_by(id=did, business_id=bid))
    if not debt:
        raise HTTPException(404, "Debt not found")
    rows = db.scalars(
        select(MpesaRequest)
        .filter_by(business_id=bid, debt_id=did)
        .order_by(MpesaRequest.created_at.desc(), MpesaRequest.id.desc())
    ).all()
    return [_serialize(r) for r in rows]


@router.post(
    "/debts/{did}/mpesa-stk",
    status_code=201,
    dependencies=[Depends(write_limit)],
)
def send_stk_push(
    did: UUID,
    data: StkRequest,
    db: DB,
    ctx: Staff,
    idempotency_key: Annotated[
        str, Header(min_length=1, max_length=128, pattern=r"^\S+$")
    ],
):
    cfg = _daraja_config()
    if not _is_configured(cfg):
        raise HTTPException(503, "M-Pesa Daraja is not configured on this server")
    if cfg["env"] == "production" and not cfg["callback_url"].startswith("https://"):
        raise HTTPException(503, "MPESA_CALLBACK_URL must use HTTPS in production")

    user, business, _ = ctx
    bid = business.id
    phone = normalize_ke_phone(data.phone)
    if data.amount != data.amount.to_integral_value():
        raise HTTPException(422, "M-Pesa STK Push requires whole KSh amounts")

    # Do not hold a row lock across the external Safaricom HTTP call; the callback re-locks Debt.
    debt = db.scalar(select(Debt).filter_by(id=did, business_id=bid))
    if not debt:
        raise HTTPException(404, "Debt not found")

    prior = db.scalar(
        select(MpesaRequest).filter_by(business_id=bid, request_key=idempotency_key)
    )
    if prior:
        if (prior.debt_id, prior.phone, prior.amount, prior.user_id) != (
            did,
            phone,
            data.amount,
            user.id,
        ):
            raise HTTPException(409, "Key already used for another M-Pesa request")
        return _serialize(prior)

    paid = db.scalar(
        select(func.coalesce(func.sum(Payment.amount), 0)).filter_by(
            business_id=bid, debt_id=did
        )
    )
    if data.amount > outstanding(debt, paid):
        raise HTTPException(422, "Amount exceeds the outstanding balance")

    response = _initiate_stk_push(
        cfg, phone, data.amount, f"LT{str(did)[:8]}", "LipaTrackPay"
    )
    checkout_id = response.get("CheckoutRequestID")
    merchant_id = response.get("MerchantRequestID")
    if response.get("ResponseCode") != "0" or not checkout_id:
        raise HTTPException(
            502, response.get("ResponseDescription") or "M-Pesa request failed"
        )

    req = MpesaRequest(
        id=uuid4(),
        business_id=bid,
        debt_id=did,
        user_id=user.id,
        phone=phone,
        amount=data.amount,
        request_key=idempotency_key,
        merchant_request_id=merchant_id,
        checkout_request_id=checkout_id,
        status="PENDING",
    )
    db.add(req)
    db.add(
        Audit(
            business_id=bid,
            user_id=user.id,
            action=f"mpesa.stk_initiated:{req.id}:{data.amount}",
        )
    )
    try:
        db.commit()
    except IntegrityError as exc:
        raise HTTPException(409, "Duplicate M-Pesa request") from exc
    db.refresh(req)
    return _serialize(req)


def _extract_metadata(callback: dict) -> tuple[Decimal | None, str | None]:
    items = callback.get("CallbackMetadata", {}).get("Item", []) or []
    values = {
        item.get("Name"): item.get("Value") for item in items if isinstance(item, dict)
    }
    raw_amount = values.get("Amount")
    amount: Decimal | None = None
    if raw_amount is not None:
        try:
            amount = Decimal(str(raw_amount)).quantize(Decimal("0.01"))
        except InvalidOperation:
            amount = None
    receipt = values.get("MpesaReceiptNumber")
    receipt_str = str(receipt).strip() if receipt else None
    return amount, receipt_str


@router.post("/mpesa/callback")
async def mpesa_callback(
    request: Request,
    db: DB,
    token: str | None = Query(default=None),
):
    cfg = _daraja_config()
    if not cfg["callback_token"]:
        raise HTTPException(503, "Callback token not configured")
    supplied = token or request.headers.get("X-Mpesa-Callback-Token", "")
    if not supplied or not hmac.compare_digest(supplied, cfg["callback_token"]):
        raise HTTPException(403, "Invalid callback token")

    try:
        payload = await request.json()
    except Exception:
        raise HTTPException(400, "Invalid JSON payload")

    stk = (
        payload.get("Body", {}).get("stkCallback")
        if isinstance(payload, dict)
        else None
    )
    if not isinstance(stk, dict) or not stk.get("CheckoutRequestID"):
        raise HTTPException(422, "Missing stkCallback data")

    checkout_id = str(stk["CheckoutRequestID"])
    result_code = stk.get("ResultCode")
    result_desc = str(stk.get("ResultDesc", ""))[:300]

    req = db.scalar(
        select(MpesaRequest)
        .filter_by(checkout_request_id=checkout_id)
        .with_for_update()
    )
    if not req:
        # Return 200 so provider does not retry unknown IDs forever.
        return {"ResultCode": 0, "ResultDesc": "Accepted"}

    # Idempotency guard: duplicate callback for an already-settled request.
    if req.status != "PENDING":
        return {"ResultCode": 0, "ResultDesc": "Accepted"}

    req.callback_received_at = func.clock_timestamp()
    req.result_code = int(result_code) if result_code is not None else None
    req.result_desc = result_desc

    if req.result_code != 0:
        req.status = "CANCELLED" if req.result_code == 1032 else "FAILED"
        db.add(
            Audit(
                business_id=req.business_id,
                user_id=req.user_id,
                action=f"mpesa.{req.status.lower()}:{req.id}:{req.result_code}",
            )
        )
        db.commit()
        return {"ResultCode": 0, "ResultDesc": "Accepted"}

    amount, receipt = _extract_metadata(stk)
    if amount is None or not receipt or amount != req.amount:
        req.status = "RECONCILE_REQUIRED"
        db.add(
            Audit(
                business_id=req.business_id,
                user_id=req.user_id,
                action=f"mpesa.reconcile_mismatch:{req.id}",
            )
        )
        db.commit()
        return {"ResultCode": 0, "ResultDesc": "Accepted"}

    # Optional strict cross-verification against Safaricom STK Query API.
    if cfg["verify_query"] != "false":
        try:
            check = _query_stk_status(cfg, checkout_id)
            if str(check.get("ResultCode")) != "0":
                req.status = "RECONCILE_REQUIRED"
                db.add(
                    Audit(
                        business_id=req.business_id,
                        user_id=req.user_id,
                        action=f"mpesa.reconcile_query_failed:{req.id}",
                    )
                )
                db.commit()
                return {"ResultCode": 0, "ResultDesc": "Accepted"}
        except HTTPException:
            req.status = "RECONCILE_REQUIRED"
            db.add(
                Audit(
                    business_id=req.business_id,
                    user_id=req.user_id,
                    action=f"mpesa.reconcile_query_error:{req.id}",
                )
            )
            db.commit()
            return {"ResultCode": 0, "ResultDesc": "Accepted"}

    duplicate_receipt = db.scalar(
        select(MpesaRequest.id).where(
            MpesaRequest.mpesa_receipt == receipt, MpesaRequest.id != req.id
        )
    )
    if duplicate_receipt:
        req.status = "RECONCILE_REQUIRED"
        db.add(
            Audit(
                business_id=req.business_id,
                user_id=req.user_id,
                action=f"mpesa.reconcile_duplicate_receipt:{req.id}:{receipt}",
            )
        )
        db.commit()
        return {"ResultCode": 0, "ResultDesc": "Accepted"}

    debt = db.scalar(
        select(Debt)
        .filter_by(id=req.debt_id, business_id=req.business_id)
        .with_for_update()
    )
    if not debt:
        req.status = "RECONCILE_REQUIRED"
        db.commit()
        return {"ResultCode": 0, "ResultDesc": "Accepted"}

    paid = db.scalar(
        select(func.coalesce(func.sum(Payment.amount), 0)).filter_by(
            business_id=req.business_id, debt_id=debt.id
        )
    )
    balance = outstanding(debt, paid)
    if req.amount > balance:
        req.status = "RECONCILE_REQUIRED"
        db.add(
            Audit(
                business_id=req.business_id,
                user_id=req.user_id,
                action=f"mpesa.reconcile_overpayment:{req.id}:{receipt}",
            )
        )
        db.commit()
        return {"ResultCode": 0, "ResultDesc": "Accepted"}

    pid = uuid4()
    db.add(
        Payment(
            created_at=func.clock_timestamp(),
            id=pid,
            business_id=req.business_id,
            debt_id=debt.id,
            user_id=req.user_id,
            request_key=f"mpesa:{req.id}",
            amount=req.amount,
            method="MPESA",
            reference=receipt,
            verification="PROVIDER_VERIFIED",
        )
    )
    # Flush the payment before pointing mpesa_requests.payment_id at it; without
    # an ORM relationship SQLAlchemy would order the UPDATE first and violate
    # the foreign key. A concurrent duplicate callback is ignored safely.
    try:
        db.flush()
    except IntegrityError:
        db.rollback()
        return {"ResultCode": 0, "ResultDesc": "Accepted"}
    new_status = "PAID" if balance == req.amount else "PARTIALLY_PAID"
    debt.status = new_status
    req.mpesa_receipt = receipt
    req.payment_id = pid
    req.status = "CONFIRMED"

    customer_name = (
        db.scalar(
            select(Customer.name).filter_by(
                id=debt.customer_id, business_id=req.business_id
            )
        )
        or "Customer"
    )
    db.add(
        Notification(
            business_id=req.business_id,
            kind="NEW_REPAYMENT",
            title=f"Repayment received: {customer_name}",
            body=(
                f"{format_ksh(req.amount)} via M-Pesa (provider-verified, {receipt}). "
                f"Status: {new_status.replace('_', ' ')}."
            ),
            entity_id=debt.id,
            dedupe_key=f"repayment:{pid}",
        )
    )
    db.add(
        Audit(
            business_id=req.business_id,
            user_id=req.user_id,
            action=f"mpesa.confirmed:{req.id}:{receipt}:{req.amount}",
        )
    )
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
    return {"ResultCode": 0, "ResultDesc": "Accepted"}
