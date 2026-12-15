import os

from dotenv import load_dotenv

load_dotenv()
secret = os.environ["JWT_SECRET"]
if len(secret) < 32:
    raise RuntimeError("Set a strong JWT_SECRET")

app_env = os.environ.get("APP_ENV", "development").strip().lower()
is_prod = app_env == "production"

cors_origins = [
    origin.strip()
    for origin in os.environ.get("CORS_ORIGINS", "").split(",")
    if origin.strip()
]
if is_prod and "*" in cors_origins:
    raise RuntimeError("Wildcard CORS_ORIGINS is not allowed in production")

if is_prod:
    email_provider = os.environ.get("EMAIL_PROVIDER", "none").strip().lower()
    frontend_url = os.environ.get("FRONTEND_URL", "").strip()
    if email_provider == "log":
        raise RuntimeError(
            "EMAIL_PROVIDER=log is not allowed in production; use resend or none"
        )
    if email_provider == "resend":
        missing = [
            key
            for key in ("RESEND_API_KEY", "EMAIL_FROM", "FRONTEND_URL")
            if not os.environ.get(key, "").strip()
        ]
        if missing:
            raise RuntimeError(
                "Missing email configuration in production: " + ", ".join(missing)
            )
        if not frontend_url.startswith("https://"):
            raise RuntimeError("FRONTEND_URL must use HTTPS in production")



def database_url() -> str:
    """Return DATABASE_URL with the psycopg 3 SQLAlchemy driver.

    Managed providers commonly hand out ``postgres://`` or ``postgresql://``,
    which SQLAlchemy would route to psycopg2. LipaTrack installs psycopg 3, so
    normalise the scheme without changing the rest of the URL.
    """
    raw = os.environ["DATABASE_URL"]
    for prefix in ("postgres://", "postgresql://"):
        if raw.startswith(prefix):
            return "postgresql+psycopg://" + raw[len(prefix) :]
    return raw

