# LipaTrack Deployment Guide

## 1. Prerequisites
- Linux server with Docker Engine + Docker Compose v2 (or Python 3.11+, PostgreSQL 16+, Node 22+, Nginx for bare-metal deploys)
- A domain name pointing to the server
- TLS certificate termination (e.g., Caddy, Nginx + Certbot, or a cloud load balancer)

HTTPS is **mandatory** in production because authentication cookies are issued with `HttpOnly`, `Secure`, and `SameSite=Lax`.

## 2. Environment configuration
Copy the template and fill in strong, unique secrets (never commit `.env` to Git):

```sh
cp .env.example .env
openssl rand -hex 32   # paste into JWT_SECRET
openssl rand -hex 24   # paste into POSTGRES_PASSWORD
```

Key variables:
- `DATABASE_URL`: PostgreSQL connection string (`postgresql+psycopg://...`).
- `JWT_SECRET`: Minimum 32 random characters. Rotating it invalidates active sessions.
- `APP_ENV`: Set to `production` to disable `/docs`, `/redoc`, and `/openapi.json`, enforce HSTS, and block wildcard CORS origins.
- `CORS_ORIGINS`: Leave empty when frontend and backend share the same origin through Nginx. Otherwise provide an explicit comma-separated allowlist (e.g., `https://app.example.co.ke`). `*` is rejected in production.
- `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_PASSWORD`: Used by `docker-compose.yml`.
- `FRONTEND_URL`: Public HTTPS URL of the app, used in password-reset links.
- `EMAIL_PROVIDER`, `RESEND_API_KEY`, `EMAIL_FROM`: Resend credentials for password reset. Use `EMAIL_PROVIDER=log` only in development.
- `MPESA_ENV`, `MPESA_CONSUMER_KEY`, `MPESA_CONSUMER_SECRET`, `MPESA_SHORTCODE`, `MPESA_PASSKEY`, `MPESA_CALLBACK_URL`, `MPESA_CALLBACK_TOKEN`, `MPESA_VERIFY_QUERY`: Optional M-Pesa Daraja settings. Leave blank to disable STK Push. In production `MPESA_CALLBACK_URL` must be a public HTTPS URL, and the callback token should be a long random value (`openssl rand -hex 24`). Keep `MPESA_VERIFY_QUERY=true` so payments are cross-checked with Safaricom before being labelled provider-verified.
- `SMS_PROVIDER`, `AT_*`, `TWILIO_*`, `SMS_WEBHOOK_URL`, `WHATSAPP_WEBHOOK_URL` (and tokens): Optional reminder delivery settings. Use `SMS_PROVIDER=none` to record attempts as skipped without sending.
- `API_UPSTREAM`: Only for the frontend container. Defaults to `backend:8000` in Docker Compose; set it to the API's private address on a PaaS.
- See [INTEGRATIONS.md](./INTEGRATIONS.md) and [GO_LIVE.md](./GO_LIVE.md) for the full Phase 8 behavior and provider setup.

`DATABASE_URL` may use `postgres://`, `postgresql://` or
`postgresql+psycopg://`; the application normalises the first two to the
installed psycopg 3 driver.

### PaaS deployment (Render, Railway, Fly.io)

Deploy three services from this repository plus managed PostgreSQL:

1. **API** — web service built from `backend/Dockerfile`; run
   `alembic upgrade head` as the release/pre-deploy command.
2. **Worker** — the same image with
   `python -m app.notifications_worker --interval 300`.
3. **Web** — service built from `frontend/Dockerfile`, with `API_UPSTREAM` set
   to the API's private host and port. The nginx container substitutes
   `API_UPSTREAM` into `default.conf.template` at startup, so the browser still
   talks to one origin and secure cookies keep working.

Do not point the frontend at the API's public URL unless you also add that
origin to `CORS_ORIGINS`; same-origin private networking is simpler and
avoids third-party cookie problems.

Both images honour the platform's `PORT` variable. The API starts with
`--no-proxy-headers`; if it sits behind a trusted proxy and per-client rate
limiting matters, override the start command with
`--proxy-headers --forwarded-allow-ips=<proxy CIDR>`, never `*` on a public
port. In production the API refuses to start with `EMAIL_PROVIDER=log`, or with
Resend selected while its credentials or an HTTPS `FRONTEND_URL` are missing.

### Mobile app

The Flutter Android client in `mobile/` points at
`https://app.yourbusiness.co.ke/api/v1` in release builds; CORS is not needed
for the native client because it talks to the API directly. Build with:

```sh
cd mobile
flutter build apk --release \
  --dart-define=API_BASE_URL=https://app.yourbusiness.co.ke/api/v1
```

Use a debug build with `http://10.0.2.2:8000/api/v1` for the Android emulator.
Release builds require HTTPS.

## 3. Deploy with Docker Compose
```sh
docker compose up --build -d
docker compose ps
```

Startup order:
1. `db` (PostgreSQL 16) starts and passes `pg_isready`.
2. `migrate` runs `alembic upgrade head` once and exits.
3. `backend` starts FastAPI (`uvicorn app.main:app`) on internal port `8000` (not exposed publicly).
4. `worker` starts `python -m app.notifications_worker --interval 300`.
5. `frontend` builds the React/Vite app and serves static assets + `/api/` reverse proxy on port `8080`.

Verify health:
```sh
curl -fsS http://127.0.0.1:8080/api/v1/health
# Expected: {"status":"ok"}
```

## 4. TLS & reverse proxy hardening
Place a TLS terminator (e.g., Caddy or host Nginx with Let's Encrypt) in front of `127.0.0.1:8080`:
- Redirect all HTTP (`:80`) traffic to HTTPS (`:443`).
- Overwrite `X-Forwarded-For` at the outermost proxy so clients cannot spoof IPs to bypass rate limiting.
- If running `backend` outside Docker Compose, never pass `--forwarded-allow-ips=*`; specify only your exact proxy IP or CIDR.
- Bind `frontend` in `docker-compose.yml` to `127.0.0.1:8080:80` when terminated by a host proxy.

## 5. Upgrades & migrations
Always back up PostgreSQL **before** running any migration (see [BACKUPS.md](./BACKUPS.md)):

```sh
# 1. Back up DB (see BACKUPS.md)
# 2. Pull updated code and rebuild
git pull
docker compose build
# 3. Apply migrations and restart services
docker compose run --rm migrate
docker compose up -d backend worker frontend
# 4. Verify schema and health
docker compose exec backend alembic check
curl -fsS https://your-domain.example/api/v1/health
```

## 6. PWA verification
After deploying over HTTPS, open the site in Chrome on Android and desktop:
- Confirm `manifest.webmanifest` loads with `application/manifest+json`.
- Confirm `/sw.js` registers cleanly without caching `/api/` responses.
- Confirm the browser offers **Install app** / **Add to Home screen**.

## 7. Security checklist before pilot
- [ ] `.env` permissions restricted (`chmod 600 .env`) and not tracked in Git.
- [ ] `APP_ENV=production` confirmed (`/docs` returns `404`).
- [ ] If M-Pesa is enabled: callback URL is public HTTPS, callback token is random, and `MPESA_VERIFY_QUERY=true`.
- [ ] SMS/WhatsApp provider credentials live only in `.env`; reminder delivery tested against the provider sandbox.
- [ ] Strong unique `JWT_SECRET` and `POSTGRES_PASSWORD`.
- [ ] HTTPS active with valid certificate and HSTS header.
- [ ] Automated daily backups configured and one restore test passed.
- [ ] Privacy notice and retention draft reviewed by legal counsel (see [PRIVACY_AND_RETENTION.md](./PRIVACY_AND_RETENTION.md)).
