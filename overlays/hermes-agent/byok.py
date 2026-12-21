import asyncio
import ipaddress
import json
import os
import secrets
import socket
import sqlite3
import threading
from collections.abc import Iterator
from concurrent.futures import Future
from contextlib import closing, contextmanager
from pathlib import Path
from typing import Any

from aiohttp import ClientError, ClientSession, ClientTimeout, DummyCookieJar, TCPConnector, web
from aiohttp.abc import ResolveResult
from aiohttp.helpers import is_ip_address
from aiohttp.resolver import ThreadedResolver
from cryptography.fernet import Fernet
from utils import atomic_yaml_write
from yarl import URL


class PublicResolver(ThreadedResolver):
    async def resolve(self, host: str, port: int = 0, family: socket.AddressFamily = socket.AF_INET) -> list[ResolveResult]:
        addresses: list[ResolveResult] = await super().resolve(host, port, family)

        for address in addresses:
            ip: ipaddress.IPv4Address | ipaddress.IPv6Address = ipaddress.ip_address(address["host"])
            if not ip.is_global or ip.is_multicast:
                raise OSError("Expected public address")

        return addresses


def endpoint_url(value: str) -> URL:
    endpoint: URL = URL(value)
    host: str = endpoint.raw_host or ""
    if endpoint.scheme != "https" or not host or is_ip_address(host) or endpoint.user is not None or endpoint.query_string or endpoint.fragment:
        raise ValueError

    return endpoint


@contextmanager
def database() -> Iterator[sqlite3.Connection]:
    with closing(sqlite3.connect(Path(os.environ["HERMES_HOME"]) / "providers.sqlite3")) as db, db:
        db.row_factory = sqlite3.Row
        db.execute("CREATE TABLE IF NOT EXISTS providers (slug TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE, endpoint TEXT NOT NULL, secret BLOB NOT NULL, enabled INTEGER NOT NULL DEFAULT 1, free_only INTEGER NOT NULL DEFAULT 0)")

        db.execute("CREATE TABLE IF NOT EXISTS model_default (provider TEXT PRIMARY KEY, model TEXT NOT NULL)")

        db.execute("CREATE TABLE IF NOT EXISTS key_requests (chat_id INTEGER NOT NULL, user_id INTEGER NOT NULL, menu TEXT NOT NULL, prompt_id INTEGER NOT NULL, slug TEXT NOT NULL, expires_at REAL NOT NULL, PRIMARY KEY (chat_id, user_id))")

        yield db


def cipher() -> Fernet:
    return Fernet((Path(os.environ["CREDENTIALS_DIRECTORY"]) / "provider-key").read_bytes())


def is_free(model: dict[str, Any]) -> bool:
    pricing: dict[str, str] = model.get("pricing") or {}

    return model["id"].endswith((":free", "-free")) or ({"prompt", "completion"} <= pricing.keys() and all(float(pricing.get(kind, 0)) == 0 for kind in ("prompt", "completion", "request")))


def client() -> ClientSession:
    return ClientSession(connector=TCPConnector(resolver=PublicResolver()), cookie_jar=DummyCookieJar(), timeout=ClientTimeout(total=None, sock_connect=10, sock_read=300))


async def forward(request: web.Request) -> web.StreamResponse:
    slug: str = request.match_info["slug"]
    auth: str = request.headers.get("Authorization", "")
    if not secrets.compare_digest(auth.encode(), f"Bearer {PROXY_TOKEN}".encode()):
        raise web.HTTPUnauthorized

    with database() as db:
        row: sqlite3.Row | None = db.execute("SELECT endpoint, secret, free_only FROM providers WHERE slug=? AND enabled", (slug,)).fetchone()
    if row is None:
        raise web.HTTPForbidden(text="This provider is turned off or removed. Pick another model with /model.")

    key: str = cipher().decrypt(row["secret"]).decode()
    target: URL = endpoint_url(row["endpoint"]) / request.match_info["operation"]
    headers: dict[str, str] = {"Authorization": f"Bearer {key}", "Content-Type": "application/json"}

    try:
        async with client() as session, session.request(request.method, target, headers=headers, data=await request.read() if request.method == "POST" else None, allow_redirects=False) as upstream:
            if upstream.status >= 400:
                # hermes tells a full context, an unknown model and a rate limit apart by the provider's own error
                forwarded: dict[str, str] = {name: value for name, value in upstream.headers.items() if name.lower().startswith(("content-type", "retry-after", "x-ratelimit-"))}

                return web.Response(status=upstream.status, headers=forwarded, body=(await upstream.read()).replace(key.encode(), b"[redacted]"))
            if upstream.status >= 300:
                raise web.HTTPBadGateway(text="The provider redirects its API to another address.")

            if request.match_info["operation"] == "models" and row["free_only"]:
                catalog: dict[str, Any] = await upstream.json()
                catalog["data"] = [model for model in catalog["data"] if is_free(model)]

                return web.Response(text=json.dumps(catalog), content_type="application/json")

            response: web.StreamResponse = web.StreamResponse(status=upstream.status, headers={"Content-Type": upstream.headers["Content-Type"]})
            await response.prepare(request)
            async for chunk in upstream.content.iter_any():
                await response.write(chunk)

            return response
    except ClientError, TimeoutError, ValueError:
        raise web.HTTPBadGateway from None


async def serve(ready: Future[int]) -> None:
    app: web.Application = web.Application(client_max_size=0)
    app.router.add_get("/{slug}/v1/{operation:models}", forward)
    app.router.add_post("/{slug}/v1/{operation:chat/completions|responses|embeddings}", forward)
    runner: web.AppRunner = web.AppRunner(app, access_log=None)
    await runner.setup()
    await web.TCPSite(runner, "127.0.0.1", 0).start()
    ready.set_result(runner.addresses[0][1])
    await asyncio.Event().wait()


# synchronous model probes can block the gateway loop while waiting for the local endpoint
PROXY_TOKEN: str = secrets.token_urlsafe(32)
PROXY_LOCK: threading.Lock = threading.Lock()
PROXY_PORT: Future[int] = Future()


def run_proxy() -> None:
    try:
        asyncio.run(serve(PROXY_PORT))
    except OSError as error:
        PROXY_PORT.set_exception(error)


def proxy_port() -> int:
    with PROXY_LOCK:
        if not PROXY_PORT.running() and not PROXY_PORT.done():
            PROXY_PORT.set_running_or_notify_cancel()
            threading.Thread(target=run_proxy, daemon=True).start()

    return PROXY_PORT.result(timeout=10)


PUBLISH_LOCK: threading.Lock = threading.Lock()


# hermes merges this file over `config.yaml` for every consumer, separate cron processes included
def publish_config() -> None:
    with PUBLISH_LOCK:
        with database() as db:
            rows: list[sqlite3.Row] = db.execute("SELECT slug, name FROM providers WHERE enabled").fetchall()
            selection: sqlite3.Row | None = db.execute("SELECT provider, model FROM model_default").fetchone()

        routes: dict[str, dict[str, str]] = {row["slug"]: {"name": row["name"], "base_url": f"http://127.0.0.1:{proxy_port()}/{row['slug']}/v1", "api_key": PROXY_TOKEN, "api_mode": "chat_completions"} for row in rows}
        config: dict[str, Any] = {"providers": routes} if routes else {}

        if selection is not None:
            config["model"] = {"provider": selection["provider"], "default": selection["model"]}
            if selection["provider"] in routes:
                # the merge keeps `key_env` of the configured model, which would win over `api_key`
                config["model"] |= {**routes[selection["provider"]], "key_env": ""}

        atomic_yaml_write(Path(os.environ["HERMES_MANAGED_DIR"]) / "config.yaml", config, create_mode=0o600)


def save_default(provider: str, *, model: str) -> bool:
    owned: bool = provider == "custom" or provider.startswith("byok-")

    with database() as db:
        # the write comes first: it locks the database, so the provider can't be turned off after the check
        db.execute("DELETE FROM model_default")
        if provider.startswith("byok-") and not db.execute("SELECT 1 FROM providers WHERE slug=? AND enabled", (provider,)).fetchone():
            raise ValueError("Provider unavailable. Reopen /model.")

        if owned:
            db.execute("INSERT INTO model_default VALUES (?, ?)", (provider, model))

    publish_config()

    return owned


def switch_provider(provider: str, *, model: str, routes: dict[str, dict[str, Any]]) -> str:
    from hermes_cli.models import cached_fetch_api_models
    from hermes_cli.runtime_provider_custom import _key_env_secret

    if provider:
        return next((slug for slug, route in routes.items() if (slug.startswith("byok-") or slug == "custom") and route["name"].casefold() == provider.casefold()), provider)

    # hermes matches typed model ids against declared catalogs only
    for slug, route in routes.items():
        if slug.startswith("byok-") or slug == "custom":
            key: str = route.get("api_key") or _key_env_secret(route, "providers.custom")
            models: list[str] | None = cached_fetch_api_models(key, route["base_url"], api_mode=route.get("api_mode"))
            if models and model in models:
                routes[slug] = {**route, "models": [model]}

    return provider


async def list_models(endpoint: URL, *, key: str) -> list[dict[str, Any]]:
    async with client() as session, session.get(endpoint / "models", headers={"Authorization": f"Bearer {key}"}, allow_redirects=False, timeout=ClientTimeout(total=15)) as response:
        if response.status in {401, 403}:
            raise PermissionError
        response.raise_for_status()

        return [model for model in (await response.json())["data"] if model["id"]]


async def find_endpoint(value: str, *, key: str) -> URL:
    if not key.isascii() or not key.isprintable():
        raise ValueError("That doesn't look like an API key.")

    try:
        endpoint: URL = endpoint_url((value if "://" in value else f"https://{value}").rstrip("/").removesuffix("/chat/completions").removesuffix("/models"))
    except ValueError:
        raise ValueError("The URL has to be a public https:// address.") from None

    # a bare domain usually serves its website at the root
    for candidate in [endpoint] if endpoint.path != "/" else [endpoint / "v1", endpoint / "api/v1", endpoint]:
        try:
            if await list_models(candidate, key=key):
                return candidate
        except PermissionError:
            raise ValueError(f"{endpoint.host} rejected the key.") from None
        except ClientError, TimeoutError, ValueError, KeyError, TypeError:
            continue

    raise ValueError(f"No model list at {endpoint.host}. Check the URL, it usually ends with /v1.")


def provider_rows() -> list[sqlite3.Row]:
    with database() as db:
        return db.execute("SELECT * FROM providers ORDER BY name").fetchall()


def provider_row(slug: str) -> sqlite3.Row | None:
    with database() as db:
        return db.execute("SELECT * FROM providers WHERE slug=?", (slug,)).fetchone()


async def add_provider(value: str, *, key: str) -> str:
    endpoint: URL = await find_endpoint(value, key=key)
    labels: list[str] = (endpoint.raw_host or "").split(".")
    base: str = labels[-2][:20]
    taken: set[str] = {row["name"] for row in provider_rows()}
    name: str = next(candidate for candidate in (base, *(f"{base}-{number}" for number in range(2, 100))) if candidate not in taken)
    slug: str = f"byok-{name}-{secrets.token_hex(6)}"

    with database() as db:
        db.execute("INSERT INTO providers(slug, name, endpoint, secret) VALUES (?, ?, ?, ?)", (slug, name, str(endpoint), cipher().encrypt(key.encode())))

    await asyncio.to_thread(publish_config)

    return slug


async def replace_key(slug: str, *, key: str) -> None:
    row: sqlite3.Row | None = provider_row(slug)
    if row is None:
        raise ValueError("This provider was removed.")

    await find_endpoint(row["endpoint"], key=key)
    with database() as db:
        db.execute("UPDATE providers SET secret=? WHERE slug=?", (cipher().encrypt(key.encode()), slug))


async def count_models(slug: str) -> int | None:
    row: sqlite3.Row | None = provider_row(slug)
    if row is None:
        return None

    try:
        models: list[dict[str, Any]] = await list_models(endpoint_url(row["endpoint"]), key=cipher().decrypt(row["secret"]).decode())
    except ClientError, OSError, ValueError, KeyError, TypeError:
        return None

    return sum(is_free(model) for model in models) if row["free_only"] else len(models)


def toggle_provider(slug: str, *, column: str) -> None:
    with database() as db:
        if column == "enabled":
            db.execute("DELETE FROM model_default WHERE provider=?", (slug,))

        db.execute(f"UPDATE providers SET {column}=NOT {column} WHERE slug=?", (slug,))

    publish_config()


def remove_provider(slug: str) -> None:
    with database() as db:
        db.execute("DELETE FROM model_default WHERE provider=?", (slug,))
        db.execute("DELETE FROM providers WHERE slug=?", (slug,))

    publish_config()
