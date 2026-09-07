"""Approved-items HTTP API. Run only on loopback behind private Tailscale Serve."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import re
import secrets
from typing import Literal
from urllib.parse import urlsplit

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import FileResponse, JSONResponse
from pydantic import BaseModel, ConfigDict, Field, StrictBool, StrictInt, StrictStr

from inbox import Inbox, InboxError, Conflict, NotFound, default_path
from promotion import Publisher

MAX_BODY = 262144
HEADERS = {
    "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer", "X-Frame-Options": "DENY",
    "Content-Security-Policy": "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'",
    "Cross-Origin-Opener-Policy": "same-origin",
    "Permissions-Policy": "camera=(), microphone=(), geolocation=()",
}


from app_config import validate_config


class Model(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)


class Capture(Model):
    request_id: StrictStr
    title: StrictStr = Field(min_length=1, max_length=240)
    notes: StrictStr = Field(default="", max_length=32000)
    workflow: Literal["inbox", "explore", "implement"] = "inbox"
    labels: list[StrictStr] = Field(default_factory=list, max_length=20)
    urls: list[StrictStr] = Field(default_factory=list, max_length=32)


class Changes(Model):
    title: StrictStr | None = Field(default=None, min_length=1, max_length=240)
    notes: StrictStr | None = Field(default=None, max_length=32000)
    workflow: Literal["inbox", "explore", "implement"] | None = None
    labels: list[StrictStr] | None = Field(default=None, max_length=20)
    urls: list[StrictStr] | None = Field(default=None, max_length=32)
    state: Literal["active", "done", "archived"] | None = None


class Edit(Model):
    request_id: StrictStr | None = None
    revision: StrictInt = Field(gt=0)
    changes: Changes


class PreviewRequest(Model):
    revision: StrictInt = Field(gt=0)
    repository: StrictStr


class PublishRequest(Model):
    confirmed: StrictBool
    preview: dict


class RetryRequest(Model):
    confirmed: StrictBool


class Boundary:
    """Authenticate before serving any content; cap actual bytes, not just Content-Length."""
    def __init__(self, app, config, csrf):
        self.app, self.config, self.csrf = app, config, csrf

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.app(scope, receive, send)
        async def respond(status, message):
            await JSONResponse({"error": message}, status_code=status, headers=HEADERS)(scope, receive, send)
        headers = {}
        for key, value in scope["headers"]:
            headers.setdefault(key.lower(), []).append(value.decode("latin1"))
        def one(key):
            values = headers.get(key, [])
            return values[0] if len(values) == 1 else None
        peer = scope.get("client")
        if (not peer or peer[0] != "127.0.0.1"
                or one(b"host") != urlsplit(self.config["origin"]).netloc
                or one(b"tailscale-user-login") != self.config["owner_login"]):
            return await respond(403, "Access denied")
        if b"origin" in headers and one(b"origin") != self.config["origin"]:
            return await respond(403, "Origin denied")
        if scope["method"] not in {"GET", "POST"}:
            return await respond(405, "Method not allowed")
        body = b""
        if scope["method"] == "POST":
            if (one(b"origin") != self.config["origin"]
                    or one(b"content-type") != "application/json"
                    or not secrets.compare_digest(one(b"x-csrf-token") or "", self.csrf)):
                return await respond(403, "Request verification failed")
            while True:
                message = await receive()
                if message["type"] == "http.disconnect":
                    return
                body += message.get("body", b"")
                if len(body) > MAX_BODY:
                    return await respond(413, "Request too large")
                if not message.get("more_body", False):
                    break
        async def replay():
            return {"type": "http.request", "body": body, "more_body": False}
        started = False
        async def protected_send(message):
            nonlocal started
            if message["type"] == "http.response.start":
                started = True
                message["headers"] = list(message.get("headers", [])) + [(k.lower().encode(), v.encode()) for k, v in HEADERS.items()]
            await send(message)
        try:
            await self.app(scope, replay if scope["method"] == "POST" else receive, protected_send)
        except Exception:
            # Never log exceptions containing private content or outgoing drafts.
            if not started:
                await respond(500, "Operation failed; reload to check its receipt before retrying")


def create_app(store: Inbox, config: dict, publisher=None):
    config = validate_config(config)
    publisher = publisher or Publisher(store, config["repositories"])
    csrf = secrets.token_urlsafe(32)
    api = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)

    @api.exception_handler(InboxError)
    async def inbox_error(request, exc):
        status = 409 if isinstance(exc, Conflict) else 404 if isinstance(exc, NotFound) else 400
        return JSONResponse({"error": str(exc)}, status_code=status)

    @api.exception_handler(RequestValidationError)
    async def invalid_request(request, exc):
        return JSONResponse({"error": "Invalid request fields"}, status_code=400)

    @api.get("/api/config")
    def app_config():
        return dict(csrf_token=csrf, capabilities=["edit-receipts-v1"], repositories=config["repositories"] if config["promotion_enabled"] else [], last_backup=store.last_backup())

    @api.get("/api/items")
    def items(q: str = "", state: str = "active", workflow: str = ""):
        if len(q) > 500:
            raise InboxError("Search is too long")
        return {"items": store.list_items(q=q, state=state, workflow=workflow)}

    @api.get("/api/items/{item_id}")
    def item(item_id: str):
        return store.get(item_id) | {"deliveries": publisher.for_item(item_id)}

    @api.post("/api/items")
    def add(payload: Capture):
        return store.add(**payload.model_dump())

    @api.post("/api/items/{item_id}/edit")
    def edit(item_id: str, payload: Edit):
        changes = payload.changes.model_dump(exclude_unset=True)
        if not changes or any(v is None for v in changes.values()):
            raise InboxError("Choose valid changes")
        return store.edit(item_id, payload.revision, changes, request_id=payload.request_id)

    def require_promotion():
        if not config["promotion_enabled"]:
            raise InboxError("Promotion is disabled; verify GitHub in the app launch context first")

    @api.post("/api/items/{item_id}/preview")
    def preview(item_id: str, payload: PreviewRequest):
        require_promotion()
        return publisher.preview(item_id, payload.revision, payload.repository)

    @api.post("/api/promotions")
    def publish(payload: PublishRequest):
        require_promotion()
        if not payload.confirmed:
            raise InboxError("Explicit publication confirmation required")
        return publisher.confirm(payload.preview)

    @api.post("/api/promotions/{operation_id}/retry")
    def retry(operation_id: str, payload: RetryRequest):
        require_promotion()
        if not payload.confirmed:
            raise InboxError("Explicit retry confirmation required")
        return publisher.retry(operation_id)

    @api.get("/api/promotions/{operation_id}")
    def delivery(operation_id: str):
        return publisher.get(operation_id)

    assets = Path(__file__).with_name("static")
    @api.get("/")
    def index():
        return FileResponse(assets / "index.html")

    @api.get("/static/app.js")
    def javascript():
        return FileResponse(assets / "app.js", media_type="text/javascript")

    @api.get("/static/review.js")
    def review_javascript():
        return FileResponse(assets / "review.js", media_type="text/javascript")

    @api.get("/static/style.css")
    def stylesheet():
        return FileResponse(assets / "style.css", media_type="text/css")

    # Outer boundary also covers framework 404/500 responses.
    return Boundary(api, config, csrf)


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", type=Path, required=True)
    parser.add_argument("--inbox", type=Path, default=default_path())
    args = parser.parse_args(argv)
    config = validate_config(json.loads(args.config.read_text()))
    store = Inbox(args.inbox)
    store.initialize()
    import uvicorn
    uvicorn.run(create_app(store, config), host="127.0.0.1", port=config["port"],
                proxy_headers=False, access_log=False, log_config=None, log_level="critical")


if __name__ == "__main__":
    main()
