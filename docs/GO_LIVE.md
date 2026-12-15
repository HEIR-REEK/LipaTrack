# LipaTrack go-live guide

This is the practical checklist for turning the working development build into
a real deployment. It covers what is already real, what you must sign up for,
and what code still needs to be written before the first real business uses it.

**Chosen stack:** managed PostgreSQL + a Docker-capable PaaS, **Resend** for
transactional email, and **Twilio** for SMS. M-Pesa and WhatsApp remain optional
until their provider accounts are ready.

## 1. What is already real

| Area | State |
|---|---|
| Accounts, login, logout | Real. Argon2 password hashing, JWT access/refresh cookies, one active session per account, rate limiting. |
| Mobile API auth | Real. Bearer access/refresh tokens for the Flutter client, rotated on refresh, stored in the device's secure storage. |
| Password reset / change | Real. Resend email, single-use hashed tokens, session invalidation, change-password in the web and mobile clients. |
| Database | Real PostgreSQL through SQLAlchemy and Alembic. No SQLite fallback. |
| Business isolation | Real. Every business-owned row carries `business_id` and every query filters by the authenticated membership. |
| Sales, stock, debts, repayments, lending | Real transactions with row locking and an immutable stock ledger. |
| Reports, notifications, exports | Real server-side calculations and generated PDF/XLSX files. |
| M-Pesa, SMS, WhatsApp | Real HTTP integrations, but **disabled until you supply credentials**. |
| Demo shop | Local development database only. No demo data is created by the app or by migrations. |

**Do not use Firebase here.** Firebase Authentication would replace the
existing account/session/membership model, and Firestore cannot provide the
row-level locking and multi-table transactions that stock deduction, debt
creation and repayments depend on. If you want managed infrastructure, use a
managed **PostgreSQL** service and keep the application as it is. Supabase is
fine as a PostgreSQL host; do not run Supabase Auth alongside LipaTrack auth.

## 2. What you must create or decide

### 2.1 PostgreSQL

You need a production database with automated backups. Options:

- Managed, closest regions to Kenya: AWS RDS `af-south-1` (Cape Town),
  Azure Database for PostgreSQL `South Africa North`, Google Cloud SQL
  `africa-south1` (Johannesburg).
- Managed, simpler: Neon, Supabase, Railway — usually EU/US regions; test
  latency from Nairobi before committing.
- Self-hosted on a Nairobi VPS: cheapest latency, but you own backups,
  patching and failover. Only choose this if you are comfortable operating
  PostgreSQL.

Provide a connection string like:

```sh
DATABASE_URL=postgresql+psycopg://USER:PASSWORD@HOST:5432/DBNAME?sslmode=require
```

Do **not** run production migrations against the local development database.

### 2.2 Domain, HTTPS and hosting

- A domain, e.g. `app.yourbusiness.co.ke`.
- TLS termination (Caddy, Nginx + Certbot, or the platform's managed TLS).
  HTTPS is mandatory: session cookies are `Secure`, and M-Pesa callbacks must
  be HTTPS in production.
- Hosting: the repository includes `backend/Dockerfile`,
  `frontend/Dockerfile`, `frontend/default.conf.template` and
  `docker-compose.yml`. A single small VPS or a Docker-capable PaaS (Render,
  Railway, Fly.io, Hetzner, DigitalOcean) works. Run the `worker` service too.

Recommended PaaS shape (Render/Railway/Fly): three services from this repo —
an **API** web service built from `backend/Dockerfile`, a **worker** using the
same image with `python -m app.notifications_worker --interval 300`, and a
**web** service built from `frontend/Dockerfile` — plus managed PostgreSQL.
Set `API_UPSTREAM` on the web service to the API's private address (for example
`lipatrack-api:8000`); the nginx container substitutes it at startup. Both
images honour the platform's `PORT` variable. Run `alembic upgrade head` as the
release/pre-deploy command. The database URL may use `postgres://`,
`postgresql://` or `postgresql+psycopg://`; the app normalises the first two to
the installed psycopg 3 driver.

The API image starts with `--no-proxy-headers` for safety. If the API is behind
a trusted platform proxy and you need per-client rate limiting, override the
start command with
`uvicorn app.main:app --host 0.0.0.0 --port $PORT --proxy-headers --forwarded-allow-ips=<proxy CIDR>`;
never use `*` on a publicly reachable port.

Production environment minimum:

```sh
APP_ENV=production
JWT_SECRET=<openssl rand -hex 32>
DATABASE_URL=<managed PostgreSQL URL>
CORS_ORIGINS=            # empty when frontend and API share an origin
POSTGRES_PASSWORD=<strong random password>   # only for docker-compose
```

Serve the frontend and `/api/` from the same origin so cookies and CORS stay
simple.

### 2.3 Email — Resend (password reset)

Password reset is implemented and uses Resend.

1. Create an account at <https://resend.com>.
2. Add and verify your sending domain (DNS records for SPF, DKIM and DMARC).
3. Create an API key.
4. Set the values below. `FRONTEND_URL` is used to build the reset link and
   must be the public HTTPS URL of the app.

```sh
FRONTEND_URL=https://app.yourbusiness.co.ke
EMAIL_PROVIDER=resend
RESEND_API_KEY=re_...
EMAIL_FROM="LipaTrack <no-reply@yourdomain.co.ke>"
```

For local development use `EMAIL_PROVIDER=log`; the reset link is printed to
the API log and nothing is sent. The API refuses to start in production with
`EMAIL_PROVIDER=log`, or with `resend` selected while `RESEND_API_KEY`,
`EMAIL_FROM` or an HTTPS `FRONTEND_URL` is missing.

### 2.4 M-Pesa Daraja

1. Create a Safaricom developer account at
   <https://developer.safaricom.co.ke>.
2. Create an app and copy the **Consumer Key** and **Consumer Secret**.
3. Sandbox: use the test shortcode/passkey published by Safaricom, or request
   sandbox credentials for your own shortcode.
4. Set a public HTTPS callback URL, e.g.
   `https://app.yourbusiness.co.ke/api/v1/mpesa/callback`.
5. Test the full STK flow in sandbox before applying for production.
6. Production: you need a registered Paybill or Till number and Safaricom
   go-live approval. Safaricom issues the production passkey.

```sh
MPESA_ENV=production
MPESA_CONSUMER_KEY=...
MPESA_CONSUMER_SECRET=...
MPESA_SHORTCODE=<Paybill or Till>
MPESA_PASSKEY=...
MPESA_CALLBACK_URL=https://app.yourbusiness.co.ke/api/v1/mpesa/callback
MPESA_CALLBACK_TOKEN=<openssl rand -hex 24>
MPESA_VERIFY_QUERY=true
```

Keep `MPESA_VERIFY_QUERY=true` in production. The app only labels a payment
`PROVIDER_VERIFIED` after Safaricom confirms it.

### 2.5 SMS reminders — Twilio

1. Create a Twilio account at <https://www.twilio.com>.
2. Request an alphanumeric sender ID (e.g. `LIPATRACK`) for Kenya, or use a
   Twilio phone number / Messaging Service. Some destinations require sender
   registration; complete it before launch.
3. Trial accounts can only message verified numbers. Upgrade the account for
   real customer traffic.
4. Set the values below.

```sh
SMS_PROVIDER=twilio
TWILIO_ACCOUNT_SID=AC...
TWILIO_AUTH_TOKEN=...
TWILIO_FROM=LIPATRACK
# Or use a Messaging Service instead of TWILIO_FROM:
# TWILIO_MESSAGING_SERVICE_SID=MG...
```

Africa's Talking, a generic SMS webhook, and WhatsApp remain available as
alternatives in `.env.example`.

### 2.6 WhatsApp reminders (optional)

WhatsApp business-initiated messages cannot be free-form. You need:

1. A Meta Business account and a WhatsApp Business App.
2. A phone number registered with WhatsApp Cloud API.
3. A permanent system-user access token and the phone number ID.
4. **Approved message templates** for payment/return reminders.

The current implementation posts free-form JSON to `WHATSAPP_WEBHOOK_URL`.
For direct Cloud API use, template support must be added before production.
Tell the implementer whether you want templates; otherwise use SMS only.

### 2.7 Backups, monitoring and operations

- Enable automated daily backups on the managed database and keep an offsite
  copy. Test one restore before go-live. See `docs/BACKUPS.md`.
- Run the `worker` service continuously for notifications.
- Monitor `GET /api/v1/health`, application logs and database disk usage.
- Set up an uptime check and an error alert (Sentry or similar is optional).
- Keep `.env` at `chmod 600` and never commit it.

### 2.8 Compliance and consent

- Finalise the privacy notice and retention policy in
  `docs/PRIVACY_AND_RETENTION.md` with a Kenyan lawyer, including ODPC
  registration where required.
- Get customer consent for SMS/WhatsApp reminders. Service messages still need
  a lawful basis and an opt-out route.
- Remember the product is recordkeeping only: no interest, credit scoring or
  debt collection.

## 3. Remaining code work before a real pilot

These are the known gaps; none are demo shortcuts, they are features not yet
built. Password reset, change password and Twilio SMS are now implemented.

1. **Email verification** (recommended once registration is public) — verify
   before creating a business, or allow a grace period.
2. **Staff account management** — Owner creates staff accounts, changes roles,
   deactivates access, with last-Owner protection and audit entries.
3. **Sale voids / reversals** — add `voided_at`/`voided_by`, restore stock via
   the ledger, define the policy for credit sales that already have payments,
   and write an audit entry. Never hard-delete financial records.
4. **Registration policy** — either keep public self-service registration or
   add `ALLOW_REGISTRATION=false` plus a first-owner bootstrap command for a
   single-business deployment.
5. **Bottom navigation / central action menu** — the requirements ask for
   Home, Customers, Add Transaction, Inventory, More; the current app uses
   page headers and a dashboard hub.
6. **WhatsApp templates** — if WhatsApp reminders are required.
7. **Production hardening review** — trusted proxy configuration, file
   permissions, secrets rotation procedure, dependency updates.

### Flutter mobile app

The Android client is in `mobile/` and already covers Bearer auth, registration,
password reset, the dashboard, account settings and the bottom-navigation shell.
Remaining mobile work before the web client can be retired:

1. Customers list, profile, create and edit.
2. Inventory list, product create/edit, restock and adjustments.
3. Cash and credit checkout with cart, review and receipt.
4. Debts, repayments, M-Pesa STK and reminders.
5. Borrowed items and returns.
6. Notifications, reports and PDF/Excel downloads.
7. Offline SQLite outbox for sales and repayments.
8. Play Store signing, release build, crash reporting and integration tests.

The mobile app points at `https://app.yourbusiness.co.ke/api/v1`; CORS is not
needed for the native client. See `docs/MOBILE.md`.

## 4. Deployment sequence

```sh
# 1. Create the production database and take note of DATABASE_URL.
# 2. On the server, copy the repository and create .env from .env.example.
cp .env.example .env
# Fill DATABASE_URL, JWT_SECRET, POSTGRES_PASSWORD, APP_ENV=production,
# SMTP_* and any integration credentials. chmod 600 .env.

# 3. Build and start.
docker compose up --build -d

# 4. Confirm migrations and health.
docker compose exec backend alembic check
curl -fsS https://app.yourbusiness.co.ke/api/v1/health

# 5. Register the real business through the UI (or create the first owner
#    with the bootstrap command once it exists).
```

Do not import the local demo database into production. Start clean; the app
has no required seed data beyond the standard units created for each new
business.

## 5. Go-live acceptance test

Run through this with the real business before announcing it:

- Register a new business with a real email and password.
- Create real products with prices, units and thresholds.
- Make a cash sale and a credit sale; confirm stock and balances.
- Record partial and final repayments; confirm status becomes PAID.
- Borrow and return items; confirm damaged items are not restored as usable.
- Export one PDF and one Excel report.
- If enabled, complete one real M-Pesa sandbox payment and one real SMS.
- Sign out, sign in on a second device, and confirm the old session is
  invalidated.
- Restore a database backup into a staging database and verify the data.
