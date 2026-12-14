# LipaTrack — Phase 1

Accounts and business registration. Use Python 3.11+, PostgreSQL and Node 22. From the repository root:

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
