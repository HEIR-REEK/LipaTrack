"""Transactional email for password resets.

Resend is the production provider. `EMAIL_PROVIDER=log` prints the message to
the server log for local development; never use it in production because the
log contains the reset link.
"""

from __future__ import annotations

import html as html_module
import json
import logging
import os
from urllib.parse import quote
import urllib.error
import urllib.request

from .config import is_prod

log = logging.getLogger("lipatrack.email")


def frontend_url() -> str:
    configured = os.environ.get("FRONTEND_URL", "").strip().rstrip("/")
    if configured:
        return configured
    return "" if is_prod else "http://localhost:5173"


def reset_link(token: str) -> str:
    base = frontend_url()
    return f"{base}/reset-password?token={quote(token, safe='')}" if base else ""


def send_email(
    to: str, subject: str, text: str, html_body: str | None = None
) -> tuple[bool, str | None]:
    """Return (sent, provider_ref_or_error). Never raises."""
    provider = os.environ.get("EMAIL_PROVIDER", "none").strip().lower()

    if provider == "log":
        # Development only: the link is intentionally visible in the log.
        log.warning(
            "EMAIL_PROVIDER=log — message to %s was not sent.\nSubject: %s\n%s",
            to,
            subject,
            text,
        )
        return True, None

    if provider != "resend":
        return False, "EMAIL_PROVIDER is not configured"

    api_key = os.environ.get("RESEND_API_KEY", "").strip()
    sender = os.environ.get("EMAIL_FROM", "").strip()
    if not api_key or not sender:
        return False, "RESEND_API_KEY or EMAIL_FROM is missing"

    payload: dict = {
        "from": sender,
        "to": [to],
        "subject": subject,
        "text": text,
    }
    if html_body:
        payload["html"] = html_body

    request = urllib.request.Request(
        "https://api.resend.com/emails",
        data=json.dumps(payload).encode("utf-8"),
        method="POST",
        headers={
            "Authorization": f"Bearer {api_key}",
            "Content-Type": "application/json",
            "Accept": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            body = json.loads(response.read().decode("utf-8") or "{}")
        return True, body.get("id")
    except urllib.error.HTTPError as error:
        detail = error.read().decode("utf-8", "replace")[:240]
        log.error("Resend rejected message to %s: %s %s", to, error.code, detail)
        return False, f"email provider rejected the message ({error.code})"
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as error:
        log.error("Could not send email to %s: %s", to, error)
        return False, "email provider unavailable"


def send_password_reset(
    to: str, token: str, minutes: int = 30
) -> tuple[bool, str | None]:
    link = reset_link(token)
    if not link:
        return False, "FRONTEND_URL is not configured"
    text = (
        "Someone asked to reset the password for your LipaTrack account.\n\n"
        f"Open this link to choose a new password (valid for {minutes} minutes):\n"
        f"{link}\n\n"
        "If you did not request this, you can ignore this email. "
        "Your password has not changed."
    )
    safe_link = html_module.escape(link, quote=True)
    html_body = (
        "<div style=\"font-family:Arial,sans-serif;line-height:1.6;color:#142533\">"
        "<h2 style=\"color:#075747\">Reset your LipaTrack password</h2>"
        "<p>Someone asked to reset the password for your LipaTrack account.</p>"
        f"<p><a href=\"{safe_link}\" style=\"background:#008561;color:#fff;"
        "padding:12px 18px;border-radius:8px;text-decoration:none;display:inline-block\">"
        "Choose a new password</a></p>"
        f"<p>This link is valid for {minutes} minutes and can be used once.</p>"
        "<p>If you did not request this, ignore this email; your password has not changed.</p>"
        "</div>"
    )
    return send_email(to, "Reset your LipaTrack password", text, html_body)
