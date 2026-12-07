# Fixtures for `semgrep --test` against semgrep.yml (SCS v1.2).

from fastapi import FastAPI, Request, Response

app = FastAPI()


# ---------------------------------------------------------------------------
# Rule 1 — no db client in route handlers
# ---------------------------------------------------------------------------

# ruleid: christex.scs.rule1.no-db-in-routes-python
from app.db import get_engine

# ok: christex.scs.rule1.no-db-in-routes-python
from app.server.data.images import delete_image


# ---------------------------------------------------------------------------
# Rule 1 — deny by default
# ---------------------------------------------------------------------------


# ruleid: christex.scs.rule1.deny-by-default-python
@app.get("/open")
async def open_route():
    return {"ok": True}


@app.get("/me")
async def me(request: Request):
    # ok: christex.scs.rule1.deny-by-default-python
    ctx = require_auth(request)
    return {"userId": ctx.user_id}


# ---------------------------------------------------------------------------
# Rule 2 — non-literal fetch / copied content-type
# ---------------------------------------------------------------------------


def proxy_bad(url: str):
    import requests

    # ruleid: christex.scs.rule2.fetch-non-literal-python
    return requests.get(url, timeout=5)


def proxy_literal():
    import requests

    # ok: christex.scs.rule2.fetch-non-literal-python
    return requests.get("https://api.example.com/health", timeout=5)


def copy_upstream(resp):
    # ruleid: christex.scs.rule2.copy-upstream-content-type-python
    return Response(resp.content, media_type=resp.headers["content-type"])


def sniffed(body: bytes, media_type: str):
    # ok: christex.scs.rule2.copy-upstream-content-type-python
    return Response(body, media_type=media_type)


# ---------------------------------------------------------------------------
# Rule 4 — secrets in URLs / loggers
# ---------------------------------------------------------------------------

import os

VENDOR_API_KEY = os.environ["VENDOR_API_KEY"]


def secret_in_query():
    # ruleid: christex.scs.rule4.secret-in-url-python
    return f"https://api.vendor.test/v1/lookup?key={os.environ['VENDOR_API_KEY']}"


def secret_in_header():
    # ok: christex.scs.rule4.secret-in-url-python
    return {"Authorization": f"Bearer {VENDOR_API_KEY}"}


# ruleid: christex.scs.rule4.logger-not-from-helper-python
import logging

# ok: christex.scs.rule4.logger-not-from-helper-python
from app.server.log import logger

logging.getLogger("x")
logger.info("ok")


# ---------------------------------------------------------------------------
# Rule 5 — vendor SDK only in app/server/vendors/
# ---------------------------------------------------------------------------

# ruleid: christex.scs.rule5.vendor-sdk-outside-wrapper-python
import stripe

# ok: christex.scs.rule5.vendor-sdk-outside-wrapper-python
from app.server.vendors.geocode import geocode

stripe, geocode


# ---------------------------------------------------------------------------
# Rule 6 — Pydantic at the boundary
# ---------------------------------------------------------------------------

from pydantic import BaseModel


class Body(BaseModel):
    submission_id: str


async def raw_json(request: Request):
    # ruleid: christex.scs.rule6.raw-json-python
    data = await request.json()
    return data


async def parsed_json(request: Request):
    # ok: christex.scs.rule6.raw-json-python
    return Body.model_validate(await request.json())


def require_auth(request: Request):
    return type("C", (), {"user_id": "x"})()
