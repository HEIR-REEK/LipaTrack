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
