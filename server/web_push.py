"""Opt-in iOS Home Screen Web Push with one-time native-app pairing."""
import base64
import hashlib
import hmac
import json
import logging
import os
import re
import secrets
from pathlib import Path
from urllib.parse import urlsplit

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi import Header, Request
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field

LOG = logging.getLogger(__name__)
FILES = Path(__file__).with_name("notifications")
ORDER = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551
ORIGIN = "https://classplus-api.onrender.com"

def b64(raw):
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")

def decode(value):
    if not re.fullmatch(r"[A-Za-z0-9_-]+", value):
        raise ValueError("Invalid base64url")
    return base64.urlsafe_b64decode(value + "=" * (-len(value) % 4))

def vapid_key():
    secret = os.getenv("WEB_PUSH_SECRET", "")
    if len(secret) < 32:
        return None
    raw = hmac.new(secret.encode(), b"classplus/web-push/vapid/v1", hashlib.sha256).digest()
    return ec.derive_private_key(int.from_bytes(raw, "big") % (ORDER - 1) + 1, ec.SECP256R1())

def public_key():
    key = vapid_key()
    if key is None:
        return None
    return b64(key.public_key().public_bytes(serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint))

def allowed_endpoint(endpoint):
    try:
        p = urlsplit(endpoint)
        host = p.hostname or ""
        return (p.scheme == "https" and re.fullmatch(r"(?:[a-z0-9-]+\.)+push\.apple\.com", host)
                and p.netloc == host and not p.fragment and not p.query
                and re.fullmatch(r"/[A-Za-z0-9._~%/-]+", p.path) is not None)
    except ValueError:
        return False

def init_web_push(c):
    c.execute("""CREATE TABLE IF NOT EXISTS web_push_pairs(
      code_hash TEXT PRIMARY KEY, session_hash TEXT NOT NULL REFERENCES sessions(token_hash) ON DELETE CASCADE,
      expires INTEGER NOT NULL)""")
    c.execute("""CREATE TABLE IF NOT EXISTS web_push_devices(
      endpoint TEXT PRIMARY KEY, session_hash TEXT NOT NULL REFERENCES sessions(token_hash) ON DELETE CASCADE,
      p256dh TEXT NOT NULL, auth TEXT NOT NULL, updated INTEGER NOT NULL)""")
    c.execute("CREATE INDEX IF NOT EXISTS web_push_session ON web_push_devices(session_hash)")

class Subscription(BaseModel):
    endpoint: str = Field(min_length=8, max_length=2048)
    p256dh: str = Field(min_length=85, max_length=90)
    auth: str = Field(min_length=21, max_length=24)

    def valid(self):
        try:
            if not allowed_endpoint(self.endpoint) or len(decode(self.auth)) != 16:
                return False
            point = decode(self.p256dh)
            if len(point) != 65 or point[0] != 4:
                return False
            ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), point)
            return True
        except ValueError:
            return False

class PairSubscription(Subscription):
    code: str = Field(min_length=30, max_length=32)

def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()

def register_web_push(app, tx, user, fail, now, rate_limit):
    def static(name, kind):
        return FileResponse(FILES / name, media_type=kind, headers={
            "Cache-Control": "no-cache", "X-Content-Type-Options": "nosniff",
            "Content-Security-Policy": "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'",
            "Referrer-Policy": "no-referrer",
        })

    @app.get("/notifications/")
    def page():
        return static("index.html", "text/html")
    @app.get("/notifications/open")
    def open_app():
        return static("open.html", "text/html")
    @app.get("/notifications/app.js")
    def app_js():
        return static("app.js", "application/javascript")
    @app.get("/notifications/open.js")
    def open_js():
        return static("open.js", "application/javascript")
    @app.get("/notifications/sw.js")
    def worker():
        return static("sw.js", "application/javascript")
    @app.get("/notifications/manifest.webmanifest")
    def manifest():
        return static("manifest.webmanifest", "application/manifest+json")
    @app.get("/notifications/style.css")
    def style():
        return static("style.css", "text/css")
    @app.get("/notifications/icon.png")
    def icon():
        return static("icon.png", "image/png")

    @app.get("/v3/web-push/config")
    def config():
        key = public_key()
        return {"configured": bool(key), "public_key": key}

    @app.post("/v3/web-push/pair")
    def pair(request: Request, authorization: str = Header(default="")):
        rate_limit(request, "web-push-pair", 20, 300)
        if not public_key():
            fail(503, "Веб-уведомления пока не настроены.")
        with tx() as c:
            user(c, authorization)
            session = digest(authorization[7:])
            code = secrets.token_urlsafe(24)
            c.execute("DELETE FROM web_push_pairs WHERE expires<=? OR session_hash=?", (now(), session))
            c.execute("INSERT INTO web_push_pairs VALUES(?,?,?)", (digest(code), session, now() + 600))
            return {"code": code, "expires_in": 600}

    @app.post("/v3/web-push/subscribe")
    def subscribe(data: PairSubscription, request: Request):
        rate_limit(request, "web-push-subscribe", 20, 300)
        if not public_key():
            fail(503, "Веб-уведомления пока не настроены.")
        if not data.valid():
            fail(400, "Подписка не поддерживается.")
        with tx() as c:
            row = c.execute("""SELECT p.session_hash,s.uid,s.expires FROM web_push_pairs p
              JOIN sessions s ON p.session_hash=s.token_hash WHERE p.code_hash=? AND p.expires>? AND s.expires>?""",
              (digest(data.code), now(), now())).fetchone()
            if not row:
                fail(400, "Код неверный или устарел. Создайте новый код в приложении.")
            c.execute("DELETE FROM web_push_pairs WHERE code_hash=?", (digest(data.code),))
            c.execute("INSERT OR REPLACE INTO web_push_devices VALUES(?,?,?,?,?)",
                      (data.endpoint, row["session_hash"], data.p256dh, data.auth, now()))
            # Bound subscriptions per account; stale/expired sessions are not targeted.
            c.execute("""DELETE FROM web_push_devices WHERE session_hash IN (SELECT token_hash FROM sessions WHERE uid=?)
                AND endpoint NOT IN (SELECT d.endpoint FROM web_push_devices d JOIN sessions s ON s.token_hash=d.session_hash
                WHERE s.uid=? ORDER BY d.updated DESC,d.endpoint LIMIT 10)""", (row["uid"], row["uid"]))
            return {"ok": True, "expires": row["expires"]}

    @app.post("/v3/web-push/status")
    def status(data: Subscription, request: Request):
        rate_limit(request, "web-push-status", 60, 300)
        with tx() as c:
            row = c.execute("""SELECT s.expires FROM web_push_devices d JOIN sessions s ON s.token_hash=d.session_hash
              WHERE d.endpoint=? AND d.p256dh=? AND d.auth=? AND s.expires>?""",
              (data.endpoint,data.p256dh,data.auth,now())).fetchone()
            return {"linked": bool(row), "expires": row["expires"] if row else None}

    @app.post("/v3/web-push/unsubscribe")
    def unsubscribe(data: Subscription, request: Request):
        rate_limit(request, "web-push-unsubscribe", 20, 300)
        with tx() as c:
            c.execute("DELETE FROM web_push_devices WHERE endpoint=? AND p256dh=? AND auth=?",
                      (data.endpoint,data.p256dh,data.auth))
            return {"ok": True}

def deliver_one(device, title, body, key):
    # Only Apple Web Push endpoints; do not follow redirects to arbitrary hosts.
    if not allowed_endpoint(device["endpoint"]):
        return 400
    import requests
    from pywebpush import webpush, WebPushException
    class NoRedirectSession(requests.Session):
        def post(self, url, *args, **kwargs):
            kwargs["allow_redirects"] = False
            return super().post(url, *args, **kwargs)
    raw = b64(key.private_numbers().private_value.to_bytes(32, "big"))
    try:
        with NoRedirectSession() as session:
            response = webpush(
                subscription_info={"endpoint": device["endpoint"], "keys": {"p256dh": device["p256dh"], "auth": device["auth"]}},
                data=json.dumps({"title": title, "body": body}, ensure_ascii=False),
                vapid_private_key=raw, vapid_claims={"sub": ORIGIN},
                ttl=300, timeout=8, requests_session=session)
            return response.status_code
    except WebPushException as error:
        return error.response.status_code if error.response is not None else 0

def send_web(tx, now, targets, title, body):
    key = vapid_key()
    if not targets or key is None:
        return
    with tx() as c:
        devices = c.execute("""SELECT d.* FROM web_push_devices d JOIN sessions s ON d.session_hash=s.token_hash
            WHERE s.expires>? AND s.uid IN (""" + ",".join("?" for _ in targets) + ")", (now(), *targets)).fetchall()
    for device in devices:
        try:
            status = deliver_one(device, title, body, key)
            if status in (404, 410):
                with tx() as c:
                    c.execute("DELETE FROM web_push_devices WHERE endpoint=? AND session_hash=?",
                              (device["endpoint"], device["session_hash"]))
            elif not 200 <= status < 300:
                LOG.warning("Web Push delivery failed: status %s", status)
        except Exception as error:
            LOG.warning("Web Push delivery failed: %s", type(error).__name__)
