from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

from .accounts import router
from .config import cors_origins, is_prod
from .debts import router as debts
from .dependencies import DB
from .exports import router as exports
from .inventory import router as inventory
from .lending import router as lending
from .mpesa import router as mpesa
from .reminders import router as reminders
from .reports import router as reports
from .sales import router as sales

app = FastAPI(
    title="LipaTrack API",
    docs_url=None if is_prod else "/docs",
    redoc_url=None if is_prod else "/redoc",
    openapi_url=None if is_prod else "/openapi.json",
)

if cors_origins:
    app.add_middleware(
        CORSMiddleware,
        allow_origins=cors_origins,
        allow_credentials=True,
        allow_methods=["GET", "POST", "PUT", "OPTIONS"],
        allow_headers=["Content-Type", "X-Business-ID", "Idempotency-Key"],
    )


@app.middleware("http")
async def security_headers(request: Request, call_next):
    response = await call_next(request)
    response.headers.setdefault("X-Content-Type-Options", "nosniff")
    response.headers.setdefault("X-Frame-Options", "DENY")
    response.headers.setdefault("Referrer-Policy", "same-origin")
    response.headers.setdefault(
        "Permissions-Policy", "camera=(), microphone=(), geolocation=()"
    )
    if request.url.path.startswith("/api/"):
        response.headers.setdefault("Cache-Control", "no-store")
    if is_prod or request.url.scheme == "https":
        response.headers.setdefault(
            "Strict-Transport-Security", "max-age=31536000; includeSubDomains"
        )
    return response


@app.get("/api/v1/health")
def health(db: DB):
    try:
        db.execute(text("SELECT 1"))
    except SQLAlchemyError:
        return JSONResponse(status_code=503, content={"status": "unavailable"})
    return {"status": "ok"}


app.include_router(router)
app.include_router(inventory)
app.include_router(sales)
app.include_router(debts)
app.include_router(lending)
app.include_router(reports)
app.include_router(exports)
app.include_router(mpesa)
app.include_router(reminders)


@app.exception_handler(RequestValidationError)
async def invalid(request: Request, exc: RequestValidationError):
    # Avoid reflecting submitted passwords or other sensitive values.
    return JSONResponse(
        status_code=422, content={"detail": "Check your details and try again."}
    )
