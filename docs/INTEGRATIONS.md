# Phase 8 integrations — design notes

Phase 8 adds four optional integrations on top of the Phase 1–7 core. None of
them changes the rule that **the server is the source of truth**: the browser
may queue intent while offline, but stock, balances, debt status and payment
verification are always decided by the API inside a transaction.

Everything below is disabled by default. Configure it through environment
variables (see `.env.example`).

## Offline queue

**Scope.** Sales and repayments are the only writes queued offline. Both
already require an `Idempotency-Key`, so replay is safe. Other actions (stock
receipts, adjustments, borrowing, returns, customer edits) require connectivity
because they do not all carry idempotency keys.

**How it works.**

1. On a network failure (`TypeError` from `fetch`), the checkout or repayment
   form calls `enqueueOffline()` instead of discarding the submission.
2. The entry is stored in IndexedDB (`lipatrack_offline_v1`) with its path,
   JSON body, label, creation time and the original `Idempotency-Key`.
3. `OfflineBar` shows queued items and, when the browser is online, a **Sync
   now** button. Items are replayed in creation order with the same key.
4. A successful replay removes the entry. A server rejection keeps it in the
   queue with the error shown, so the user can inspect history and discard it.
5. Entries are tagged with the signed-in account email. A different account
   signing in on the same device never replays another account's queue, and
   `syncOfflineQueue` refuses to run without a known owner.

**Privacy.** Queued bodies contain customer IDs and amounts. They live only in
that device's IndexedDB, never in the service-worker cache. API responses are
never cached (`sw.js` skips `/api/`). IndexedDB can be unavailable in private
browsing; queueing then fails with a visible message rather than pretending the
submission was saved.

**Trade-off.** A sale queued offline may still be rejected later, for example
because another device sold the last stock. LipaTrack keeps the rejected entry
visible; it is not silently forced through and it never creates a partial
server record.

## M-Pesa Daraja (STK Push)

**Endpoints.**

- `GET /api/v1/mpesa/status` — whether Daraja is configured and which
  environment is used.
- `GET /api/v1/debts/{id}/mpesa-requests` — STK request history for a debt.
- `POST /api/v1/debts/{id}/mpesa-stk` — start an STK Push. Requires an
  `Idempotency-Key` header and `{"phone": "0712345678", "amount": "1500.00"}`.
- `POST /api/v1/mpesa/callback` — Safaricom callback, authenticated by a
  shared token.

**UI.** A debt's detail page shows **Pay with M-Pesa** when the integration is
configured. The form is prefilled with the customer's phone number and the
whole-shilling balance; amounts must be whole KSh. The request history lists
each attempt with a status label and refreshes every five seconds while a
request is pending (or on **Check status**). Requests needing review carry an
explanation and the suggestion to record a manual M-Pesa repayment if the
money really moved.

**Configuration.** `MPESA_CONSUMER_KEY`, `MPESA_CONSUMER_SECRET`,
`MPESA_SHORTCODE`, `MPESA_PASSKEY`, `MPESA_CALLBACK_URL` and
`MPESA_CALLBACK_TOKEN` must all be set. `MPESA_ENV` selects sandbox or
production. The callback URL must be publicly reachable over HTTPS in
production; the server appends `?token=<MPESA_CALLBACK_TOKEN>` and rejects
callbacks that do not supply a matching query token or
`X-Mpesa-Callback-Token`.

**Request rules.**

- Amounts must be whole Kenyan Shillings, greater than zero and no more than
  the outstanding balance.
- The phone number is normalised to `2547XXXXXXXX` / `2541XXXXXXXX`.
- Retrying with the same key and body returns the existing request without
  calling Safaricom again. Reusing a key for different data returns `409`.
- A debt row is not locked across the outbound HTTP call; the callback locks it
  again before recording the payment.

**Callback rules.**

- Unknown checkout IDs are acknowledged with `200` so Safaricom stops
  retrying; they create no records.
- Duplicate callbacks for a request that is no longer `PENDING` are
  acknowledged without recording a second payment.
- A non-zero `ResultCode` marks the request `CANCELLED` (1032) or `FAILED` and
  records an audit entry.
- A successful callback records a `Payment` with method `MPESA` and
  verification `PROVIDER_VERIFIED` only when the amount matches the request,
  the receipt number is new, the debt still has sufficient balance, and (with
  `MPESA_VERIFY_QUERY=true`, the default) the STK Query API also reports
  success.
- Any mismatch sets the request to `RECONCILE_REQUIRED`, writes an audit entry
  and creates **no** payment. An operator can inspect the request history and,
  if funds really moved, record a manual M-Pesa repayment; manual records are
  always labelled `MANUAL`, never provider-verified.
- A confirmed callback creates the `NEW_REPAYMENT` notification atomically with
  the payment.

**Testing.** Set `MPESA_VERIFY_QUERY=false` and stub the provider when running
automated tests; the test suite never calls Safaricom.

## PDF and Excel exports

`GET /api/v1/reports/{sales|debts|inventory|borrowings|repayments}/export`
accepts `format=pdf` (default) or `format=xlsx` plus the same filters as the
matching report endpoint (`period`, `start`, `end`, `status`, `overdue_only`,
`low_stock_only`, `customer_id`).

- Owners and Managers may export every report. Storekeepers may export only
  inventory. Cashiers cannot export.
- The Reports page exposes **Export PDF** and **Export Excel** for the current
  tab; the active date range, status and low-stock filters are carried into the
  download.
- Each export writes `report.exported:<report>:<format>` to the audit log and
  returns an attachment named `lipatrack-<report>-<date>.<format>`.
- Files are generated with the Python standard library (no extra runtime
  dependency). PDFs are landscape A4 and paginate automatically. Excel cells
  that begin with `=`, `+`, `-`, `@`, tab or carriage return are prefixed with
  an apostrophe to prevent spreadsheet formula injection, and sheet names are
  sanitised.

## SMS and WhatsApp reminders

**Endpoints (Owner/Manager only).**

- `GET /api/v1/reminders/status` — which channels are configured.
- `GET /api/v1/reminders` — last 100 reminder records with customer names.
- `POST /api/v1/reminders/send` —
  `{"kind": "OVERDUE_DEBT" | "OVERDUE_BORROWING", "entity_id": "<uuid>", "channel": "SMS" | "WHATSAPP"}`.

**UI.** Owners and Managers see **Send reminder** on unpaid debt details and
overdue borrowings. Opening it selects an available channel and requires a
second click before sending, with a warning that a real message may incur
provider charges. The result (sent, failed or skipped) is shown inline.

**Providers.** `SMS_PROVIDER=none` records every attempt as
`SKIPPED_UNCONFIGURED` without contacting anything. `SMS_PROVIDER=webhook`
posts `{"channel", "to", "message"}` to `SMS_WEBHOOK_URL`; WhatsApp uses
`WHATSAPP_WEBHOOK_URL`. `SMS_PROVIDER=africastalking` uses `AT_USERNAME`,
`AT_API_KEY`, optional `AT_SENDER_ID` and `AT_ENV`. `SMS_PROVIDER=twilio` uses
`TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKEN` and either `TWILIO_FROM` or
`TWILIO_MESSAGING_SERVICE_SID`, posting to the Twilio Messages API.

**Behaviour.**

- Phone numbers must be valid Kenyan numbers and the customer must have one
  saved.
- A fully paid debt, or a borrowing with nothing outstanding, is rejected.
- One reminder per entity, channel and Nairobi calendar day. A repeat returns
  `409` (deduplicated in the database as well, so concurrent requests cannot
  double-send).
- The message is rendered and sent synchronously. The outcome is stored as
  `SENT`, `FAILED` (with the provider error) or `SKIPPED_UNCONFIGURED`, and an
  audit entry is written.
- Reminders never change balances, stock or debt status.

## Verification

```sh
cd backend
alembic upgrade head
alembic check
python -m pytest -q          # includes tests/test_integrations.py

cd ../frontend
npm ci
npm run build
npm test                     # requires API, Vite and a disposable database
```
