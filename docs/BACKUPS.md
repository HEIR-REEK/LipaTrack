# LipaTrack Database Backup & Restore Runbook

This runbook covers the hosted web application's PostgreSQL database only. It does not back up [the standalone Android app's SQLite records](MOBILE.md).

Back up PostgreSQL **every day** and **immediately before every Alembic migration** in production. Store encrypted backups off the primary server (e.g., encrypted object storage or a separate host).

## 1. Create a backup

### Docker Compose
```sh
mkdir -p backups
chmod 700 backups
STAMP=$(date -u +"%Y%m%dT%H%M%SZ")
docker compose exec -T db sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' \
  > "backups/lipatrack-${STAMP}.dump"
```

### Bare-metal PostgreSQL
```sh
mkdir -p backups
chmod 700 backups
STAMP=$(date -u +"%Y%m%dT%H%M%SZ")
pg_dump --format=custom --no-owner --no-privileges \
  --file="backups/lipatrack-${STAMP}.dump" "$DATABASE_URL"
```

Verify the backup archive is readable:
```sh
pg_restore --list "backups/lipatrack-${STAMP}.dump" | head -n 20
```

## 2. Encrypt backups before offsite upload
```sh
gpg --symmetric --cipher-algo AES256 "backups/lipatrack-${STAMP}.dump"
# Upload backups/lipatrack-${STAMP}.dump.gpg to offsite storage
```

Never commit `*.dump`, `*.sql`, `*.bak`, or `backups/` to Git (they are ignored in `.gitignore`).

## 3. Automated daily cron example
```cron
# Run daily at 02:30 EAT (23:30 UTC)
30 23 * * * cd /srv/lipatrack && mkdir -p backups && docker compose exec -T db sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' > "backups/lipatrack-$(date -u +\%Y\%m\%dT\%H\%M\%SZ).dump" && find backups -name 'lipatrack-*.dump' -mtime +30 -delete
```

Keep:
- Daily backups for **30 days**
- Monthly archive backups for **7 years** (aligned with tax/accounting retention needs — confirm with your accountant/legal advisor)

## 4. Restore drill (test monthly on a disposable DB)
A backup is only reliable once you have restored it.

```sh
# 1. Create a fresh empty database
createdb lipatrack_restore_test

# 2. Restore into it
pg_restore --no-owner --no-privileges --dbname=lipatrack_restore_test \
  "backups/lipatrack-YYYYMMDDTHHMMSSZ.dump"

# 3. Spot-check row counts
psql lipatrack_restore_test -c "SELECT 'businesses', count(*) FROM businesses UNION ALL SELECT 'sales', count(*) FROM sales UNION ALL SELECT 'debts', count(*) FROM debts UNION ALL SELECT 'payments', count(*) FROM payments UNION ALL SELECT 'audit_logs', count(*) FROM audit_logs;"

# 4. Drop the disposable database when done
dropdb lipatrack_restore_test
```

## 5. Production restore procedure
1. Stop `backend`, `worker`, and `frontend` so no new writes arrive.
2. Take a safety snapshot of the current database if accessible.
3. Restore the chosen backup into a clean database with `pg_restore --clean --if-exists`.
4. Run `alembic current` to confirm the schema revision matches the deployed code.
5. Start `backend`, `worker`, and `frontend`, and verify `/api/v1/health` and login/dashboard flows.
