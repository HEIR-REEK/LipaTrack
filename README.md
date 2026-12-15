# LipaTrack

Business management for Kenyan small businesses: inventory, cash and credit sales, customer debts, repayments and borrowed items.

## Flutter Android app (offline)

Run the standalone app in [`mobile/`](mobile/) with no server or internet connection:

```sh
cd mobile
flutter pub get
flutter run
```

Create a local account with a username and PIN. Business records are stored in SQLite on the device. Existing web accounts and records are separate and are not imported or synced. See [mobile setup and storage](docs/MOBILE.md).

## React web app and API

The web app still uses the FastAPI backend and PostgreSQL. Backend: Python 3.11+ and PostgreSQL. Web: Node 22. From the repository root:

```sh
python -m venv .venv
source .venv/bin/activate
pip install -r backend/requirements.txt
cp .env.example .env
openssl rand -hex 32
```

Set JWT_SECRET in .env to the generated value. Set DATABASE_URL to an empty database you own, e.g. `postgresql+psycopg://username:password@localhost:5432/lipatrack`.

```sh
cd backend
alembic upgrade head
python -m pytest -q
uvicorn app.main:app --no-proxy-headers
```

In another terminal:

```sh
cd frontend
npm ci
npm run build
npm run dev
```

Open http://localhost:5173 in a top-level tab (HTTPS required outside localhost). Create an account, check the business and Owner role, sign out and sign back in. API docs: http://localhost:8000/docs. Set X-Business-ID to select a membership; default is the earliest membership. One active session per account. Signing in on another device invalidates the previous session. Backend tests roll back their PostgreSQL transactions.

## Accounts, password reset and email

Set `EMAIL_PROVIDER=resend`, `RESEND_API_KEY`, `EMAIL_FROM` and `FRONTEND_URL` to send password-reset emails through [Resend](https://resend.com). For local development set `EMAIL_PROVIDER=log`; the reset link is printed to the API log instead of being sent. Never use `log` in production.

Forgot password is available from the sign-in page. Reset links are single-use, expire after 30 minutes, and sign out every device when used. Signed-in users can change their password from Dashboard → **Account**; changing it rotates the session and signs out other devices. See [docs/GO_LIVE.md](docs/GO_LIVE.md) for the full email and deployment setup.

## Phase 1.1 checks

On existing installs, reinstall backend requirements and run `alembic upgrade head` from backend before restarting. Run `alembic check` to verify the schema. The new auth_windows table shares the 30 auth requests per client IP per calendar minute limit across workers. It stores HMAC identifiers and prunes old windows on traffic. Local Vite users share a proxy address. In deployment, configure the reverse proxy to overwrite forwarding headers and enable Uvicorn proxy headers only for explicitly trusted proxy addresses.

For browser tests run both servers above on a disposable development database (browser tests create real test accounts). From frontend:

```sh
npx playwright install --with-deps chromium
npm test
```

Alternatively set CHROMIUM_PATH to a compatible installed binary. These checks use Chromium at 390px and 1280px, not physical phones. They test registration, persistence, refresh, server error recovery, logout failure and sign-in. Wait until the next minute if repeated runs hit the auth limit.

## Phase 2 — inventory

With the API stopped, activate the environment and run `cd backend`, `alembic upgrade head`, `alembic check` and `python -m pytest -q`. Restart the servers as above. In frontend run `npm run build` and `npm test`.

Sign in → Open inventory → Add product. Enter Sugar, Food, cost 140, selling price 180, kg, opening stock 50 and threshold 5. Restock 1500 g to reach 51.5 kg. Adjust by -47 with a reason to reach 4.5 kg and trigger low stock. Edit the price and reload to verify persistence. Cashiers can only view; Owners, Managers and Storekeepers can write.

Prices, threshold and stock are per product unit. That unit cannot be edited after creation. Define custom units via Custom unit: e.g. one sack = 25 kg. Receipts and signed adjustments accept compatible units and convert to the product unit. Whole-unit rules apply before and after conversion. Quantities support six decimal places, KSh prices two. Receipt cost snapshots use the current product cost. Enter stock corrections as adjustments, never by editing a balance. Use a unique optional product code per business.

API under `/api/v1`: GET/POST products, PUT products/{id}, GET inventory, POST units, POST inventory/receipts and inventory/adjustments. See `/docs` on the API for request schemas.

## Phase 3 — customers and checkout

Stop the API and back up any data you need. From backend with the virtual environment active run `alembic upgrade head`, `alembic check`, `python -m pytest -q`, then restart the API. From frontend run `npm ci`, `npm run build`, `npm run dev`, and in a second terminal `npm test` using the disposable development database. The Playwright suite includes a simultaneous checkout test against the live API.

From Dashboard use Customers to add or edit contacts and view their sales. Add transaction → Cash sale → choose Sugar (KSh 180/kg), enter 1.5 kg, review KSh 270, then confirm. Check the printable receipt in Sales history and inventory (50 kg becomes 48.5 kg). Credit sale requires a registered customer and creates one UNPAID debt. Repayment entry is not part of Phase 3.

Owners, Managers and Cashiers can use checkout. Only Owners and Managers may enter a fixed KSh discount. The server calculates each line from the current selling price and converted product quantity, rounds half up to two decimals, then subtracts the discount. Receipts display quantities in the product's stock unit. POST /api/v1/sales requires an Idempotency-Key header. Reuse the same key and body when retrying an uncertain submission. A changed order needs a new key. The review screen keeps its key for retries until the cart is edited or the page is left; check Sales history before recreating an interrupted order. API routes under /api/v1: GET/POST customers, GET/PUT customers/{id}, GET/POST sales, GET sales/{id}.

## Phase 4 — debts and repayments

Back up the database and stop the API before upgrading. With the virtual environment active, run `alembic upgrade head`, `alembic check` and `python -m pytest -q` in backend. Restart the API and frontend as above. Run `npm run build` and `npm test` in frontend against a disposable development database.

Open Dashboard → Debts, select a credit sale, and choose Record repayment. Test KSh 5,000 with installments of 1,500, 2,000 and 1,500. Customers → Profile displays sales, debts, total outstanding and manual repayment records. Owner, Manager and Cashier have access. Manual M-Pesa entries do not collect or verify funds.

`GET /api/v1/debts` accepts status (UNPAID, PARTIALLY_PAID, PAID), customer_id, and include_payments=true with a customer. `GET /api/v1/debts/{id}` includes payment history. `POST /api/v1/debts/{id}/payments` requires an Idempotency-Key header and JSON such as `{"amount":"1500.00","method":"CASH"}`. MPESA also supported; reference optional. Retry the same payload with the same key for an uncertain submission. Check history before reopening a form since a new form generates a new key. A reference alone is not a duplicate check.

## Phase 5 — borrowed items

Back up the database and stop the API. In backend with the environment active, run `alembic upgrade head`, `alembic check`, and `python -m pytest -q`. Restart the app. From frontend run `npm run build` and `npm test` with the disposable development database.

Dashboard → Borrowed items → Add item (Owner/Manager). Register 20 crates. Create a customer under Customers if needed. Borrow 5 with an expected return date. Record 2 Good, 1 Damaged, then 2 Good; Items shows 19 available and History shows the closed record. Owner, Manager and Cashier can borrow and record returns. Customer profiles link to filtered history. Overdue means outstanding after the due date in Africa/Nairobi.

GET/POST `/api/v1/items-for-lending`, PUT `/api/v1/items-for-lending/{id}`, GET/POST `/api/v1/borrowings`, POST `/api/v1/borrowings/{id}/returns`. For safe retries send the same UUID Idempotency-Key and payload for borrowing/return requests. GOOD restores availability; DAMAGED and MISSING are final dispositions reducing outstanding but not restoring usable stock. Closed (RETURNED) means all quantities accounted for, not necessarily usable. No automatic charges, sales or financial debts. Pool total includes damaged and missing quantities; editing total changes availability by the same delta.

## Phase 6 — dashboard, reports and notifications

Back up the database and stop the API. In backend with the virtual environment active, run `alembic upgrade head`, `alembic check` and `python -m pytest -q`. Restart the API and frontend as above. From frontend run `npm run build` and `npm test` against a disposable development database.

Dashboard displays live metrics in `Africa/Nairobi` time: sales today (total, cash vs credit), outstanding debts (with overdue count for unpaid/partially paid debts older than 30 days), total customers, low-stock products, overdue borrowed items, and recent transactions. Role access: Owners and Managers see all reports and notifications; Cashiers see operational dashboard totals and repayment/overdue alerts (no reports); Storekeepers see low-stock inventory dashboard and the inventory report only.

API routes under `/api/v1`: `GET /dashboard`, `GET /reports/sales` (`period=daily|weekly|monthly`, `start`, `end`), `GET /reports/debts` (`status`, `overdue_only`), `GET /reports/inventory` (`low_stock_only`), `GET /reports/borrowings`, `GET /reports/repayments` (`start`, `end`, `customer_id`), `GET /notifications` (`unread_only`), `POST /notifications/refresh`, `POST /notifications/{id}/read`, and `POST /notifications/read-all`.

Run the background notifications worker from `backend/`:

```sh
python -m app.notifications_worker --once
# Or continuously (default every 300s):
python -m app.notifications_worker --interval 300
```

Repayments also record a `NEW_REPAYMENT` notification atomically inside the repayment transaction, labelled manual unless verified by a provider. Notifications use `read_at` timestamps instead of hard deletes and deduplicate per business and day.

## Phase 7 — security, PWA and deployment

Hardening, audit logging, installable PWA assets, Docker deployment, backup instructions, and KDPA privacy/retention drafts:

- Security headers (`X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`, `Permissions-Policy`, `Cache-Control: no-store` on `/api/`, and HSTS over HTTPS / in production).
- Explicit `CORS_ORIGINS` allowlist (empty by default for same-origin proxy; wildcard rejected when `APP_ENV=production`). API docs disabled when `APP_ENV=production`.
- Rate limiting on auth endpoints (`30/min` per IP) and sensitive write endpoints (`120/min` per IP): `POST /api/v1/sales`, `POST /api/v1/debts/{id}/payments`, `POST /api/v1/inventory/receipts`, `POST /api/v1/inventory/adjustments`, and `POST /api/v1/notifications/refresh`.
- Health check endpoint: `GET /api/v1/health`.
- Audit trail logging for price changes, stock receipts/adjustments, sales/discounts, payments, lending pool adjustments, and sessions. View via `GET /api/v1/audit-logs` (`Owner`/`Manager` only, business-scoped).
- Installable PWA: `frontend/public/manifest.webmanifest`, `icon.svg`, `icon-192.png`, `icon-512.png`, `icon-512-maskable.png`, and `sw.js` (app-shell only; `/api/` responses are never cached). Registered in production builds.
- Deployment & compliance docs:
  - [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) (`backend/Dockerfile`, `frontend/Dockerfile`, `frontend/default.conf.template`, `docker-compose.yml`)
  - [docs/BACKUPS.md](docs/BACKUPS.md)
  - [docs/PRIVACY_AND_RETENTION.md](docs/PRIVACY_AND_RETENTION.md) (draft — requires legal review before live pilot)
  - [docs/GO_LIVE.md](docs/GO_LIVE.md) (production accounts, providers, deployment sequence)

Note: Staff account management / role-change endpoints and sale voids are not yet built in this repository; add matching audit log entries whenever those endpoints are introduced.

## Phase 8 — offline queue, M-Pesa, exports and reminders

Back up the database and stop the API before upgrading. In backend with the virtual environment active, run `alembic upgrade head`, `alembic check` and `python -m pytest -q`. Restart the API and frontend as above. From frontend run `npm run build` and `npm test` against a disposable development database.

All Phase 8 integrations are optional and disabled until configured. Full design notes, request rules and failure handling are in [docs/INTEGRATIONS.md](docs/INTEGRATIONS.md). Settings live in `.env.example` under the M-Pesa and SMS/WhatsApp blocks.

### Offline queue

While the browser is offline, confirmed cash/credit sales and repayments are stored in IndexedDB with their original `Idempotency-Key` instead of being lost. A bar at the top of every signed-in page lists queued items and offers **Sync now** when the connection returns; replays run in order. Server validation still decides the outcome, so a queued sale can be rejected (for example if stock ran out) and will stay visible for review. Queue entries are tagged with the account that created them and are never replayed into a different account. Only sales and repayments are queued; inventory, lending and customer edits need connectivity.

### M-Pesa Daraja

Set `MPESA_ENV`, `MPESA_CONSUMER_KEY`, `MPESA_CONSUMER_SECRET`, `MPESA_SHORTCODE`, `MPESA_PASSKEY`, `MPESA_CALLBACK_URL` and `MPESA_CALLBACK_TOKEN` to enable STK Push. `GET /api/v1/mpesa/status` reports whether it is configured. On a debt's detail page, **Pay with M-Pesa** opens a form prefilled with the customer's phone and balance; the **M-Pesa requests** panel shows each attempt and refreshes while a request is pending. Start a request with `POST /api/v1/debts/{id}/mpesa-stk`, an `Idempotency-Key` header and JSON such as `{"phone":"0712345678","amount":"1500.00"}`; amounts must be whole KSh and no more than the balance. Retrying the same key and body does not call Safaricom again.

Callbacks must present the configured `?token=` or `X-Mpesa-Callback-Token`. Duplicate callbacks and unknown checkout IDs are acknowledged without side effects. A payment is recorded as `MPESA` / `PROVIDER_VERIFIED` only after the callback amount matches the request, the receipt is new, the balance is sufficient and — with `MPESA_VERIFY_QUERY=true` (the default) — the STK Query API also confirms it. Anything else becomes `RECONCILE_REQUIRED` with an audit entry and no payment; inspect `GET /api/v1/debts/{id}/mpesa-requests`. Manually entered M-Pesa repayments remain labelled `MANUAL`. Set `MPESA_VERIFY_QUERY=false` for sandbox testing.

### PDF and Excel exports

`GET /api/v1/reports/{sales|debts|inventory|borrowings|repayments}/export?format=pdf|xlsx` accepts the same filters as the matching report. The Reports page exposes **Export PDF** and **Export Excel** buttons that apply the current tab and filters. Owner and Manager can export all reports, Storekeeper only inventory, Cashier none. Each export is audited and generated with the standard library; spreadsheet formula injection is neutralised.

### SMS and WhatsApp reminders

Set `SMS_PROVIDER=none` (record attempts as skipped), `webhook` (with `SMS_WEBHOOK_URL`), `africastalking` (with `AT_USERNAME` and `AT_API_KEY`) or `twilio` (with `TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKEN` and either `TWILIO_FROM` or `TWILIO_MESSAGING_SERVICE_SID`); WhatsApp uses `WHATSAPP_WEBHOOK_URL`. Owners and Managers see **Send reminder** on unpaid debt details and overdue borrowings, with a confirmation step before a real message is sent. They can also check `GET /api/v1/reminders/status`, list `GET /api/v1/reminders`, and send `POST /api/v1/reminders/send` with `{"kind":"OVERDUE_DEBT"|"OVERDUE_BORROWING","entity_id":"...","channel":"SMS"|"WHATSAPP"}`. Reminders are limited to one per item, channel and Nairobi day, record `SENT`/`FAILED`/`SKIPPED_UNCONFIGURED`, and never change balances or stock.
