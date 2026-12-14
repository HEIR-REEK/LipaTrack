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
uvicorn app.main:app
```

In another terminal:

```sh
cd frontend
npm ci
npm run build
npm run dev
```

Open http://localhost:5173 in a top-level tab (HTTPS required outside localhost). Create an account, check the business and Owner role, sign out and sign back in. API docs: http://localhost:8000/docs. Set X-Business-ID to select a membership; default is the earliest membership. One active session per account. Auth limit is in-memory per client IP per process (shared behind a proxy); configure trusted proxy handling and shared limits before deployment. Tests use a rolled-back PostgreSQL transaction; use a development database only.
