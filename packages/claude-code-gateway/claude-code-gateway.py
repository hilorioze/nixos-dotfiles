import asyncio
import datetime
import json
import os
import time
import uuid
from collections import Counter
from collections.abc import Callable
from pathlib import Path
from typing import Any

import aiohttp
from aiohttp import web
from claude_code_quotas import describe_quota, is_reset
from cliproxyapi_accounts import (
    ACCOUNT_ERRORS,
    CLIPROXYAPI_TIMEOUT,
    CLIPROXYAPI_URL,
    FETCHERS,
    call_management,
    format_window_length,
    list_key_accounts,
    print_account_error,
    read_key,
)

HOST: str = os.environ["CLAUDE_CODE_GATEWAY_HOST"]
PORT: int = int(os.environ["CLAUDE_CODE_GATEWAY_PORT"])

SESSIONS_PATH: Path = Path(os.environ["STATE_DIRECTORY"]) / "sessions.json"

CLAUDE_CATALOG_URL: str = "https://downloads.claude.ai/model-catalog/v1/catalog.json"  # what claude orders its own picker by

CLOAK_PREFIX: str = "claude-fable-5-dd-"  # cliproxyapi's disguise for foreign ids: claude lists only claude-like ones

BEHAVES_AS: str = "claude-opus-5-5"  # claude knows a foreign model only through a catalog one: set the most capable one claude doesn't gate behind usage credits

EFFORT_LEVELS: tuple[str, ...] = ("low", "medium", "high", "xhigh", "max")

FRAMING_HEADERS: set[str] = {"connection", "content-length", "host", "transfer-encoding"}  # aiohttp frames both directions itself

CLASSIFIER_PROMPT: str = "You are a security monitor for autonomous AI coding agents."  # auto mode's local check, sent when the api gives no verdict of its own
QUICK_CHECK_STOP: str = "</block>"  # the check's first stage asks for a bare verdict in 64 tokens and stops at its closing tag; the reasoning second stage has no stop

# what each agent checks its actions with: codex the auto-review model of its catalog
REVIEWERS: dict[str, str] = {
    "codex": "codex/codex-auto-review",
    "opencode-go": "opencode-go/hy4-flash-free",  # go has no review model; a free one keeps every check out of the shared allowance
}

# what each provider runs auxiliary tasks (web fetch extraction, session naming) with
HELPERS: dict[str, str] = {
    "codex": "codex/gpt-5.6-luna",
    "opencode-go": "opencode-go/hy4-flash-free",
}

# what each provider searches the web with where its helper can't: go ignores claude's server-side `web_search` tool and answers from memory
SEARCHERS: dict[str, str] = {
    "opencode-go": "codex/gpt-6-luna",
}

# picker names of the providers whose prefix doesn't read as one
PROVIDER_NAMES: dict[str, str] = {
    "opencode-go": "OpenCode Go",
}

QUOTA_MIN_AGE: float = 30  # the status line renders many times per turn
QUOTA_MAX_AGE: float = 300  # the subscriptions are spent outside cliproxyapi too

PICKER_QUOTA_TIMEOUT: float = 2  # the wrapper waits for the picker before claude starts
PICKER_CATALOG_TIMEOUT: float = 2
STATUS_LINE_QUOTA_TIMEOUT: float = 1

refreshes: dict[str, asyncio.Task[None]] = {}

attempted_at: dict[str, float] = {}
snapshots: dict[str, dict[str, Any]] = {}

claude_lineup: dict[str, Any] = {}


def read_sessions() -> dict[str, dict[str, Any]]:
    if SESSIONS_PATH.is_file():
        saved: dict[str, str | dict[str, Any]] = json.loads(SESSIONS_PATH.read_text())

        return {session: {"provider": state} if isinstance(state, str) else state for session, state in saved.items()}

    return {}


def write_session(session: str, **updates: Any) -> None:
    previous: dict[str, Any] = sessions.get(session, {})
    updated: dict[str, Any] = previous | updates
    if previous == updated:
        return

    sessions[session] = updated
    SESSIONS_PATH.write_text(json.dumps(sessions))


sessions: dict[str, dict[str, Any]] = read_sessions()


def read_claude_quota(quota: dict[str, Any]) -> list[dict[str, Any]]:
    signals: dict[str, str] = quota["signals"]

    return [
        {
            "label": window,
            "remaining": 100 - float(signals[f"anthropic-ratelimit-unified-{window}-utilization"]) * 100,
            "resets_at": float(signals[f"anthropic-ratelimit-unified-{window}-reset"]),
        }
        for window in ("5h", "7d")
        if f"anthropic-ratelimit-unified-{window}-utilization" in signals
    ]


def read_codex_quota(quota: dict[str, Any]) -> list[dict[str, Any]]:
    signals: dict[str, str] = quota["signals"]
    observed_at: float = datetime.datetime.fromisoformat(quota["observed_at"]).timestamp()

    windows: list[dict[str, Any]] = []

    for name in ("primary", "secondary"):
        if f"x-codex-{name}-used-percent" not in signals:
            continue

        reset_at: str | None = signals.get(f"x-codex-{name}-reset-at")

        windows.append({
            "label": format_window_length(int(signals[f"x-codex-{name}-window-minutes"]) * 60),  # the primary window is 5h on plus, 30d on free
            "remaining": 100 - float(signals[f"x-codex-{name}-used-percent"]),
            "resets_at": float(reset_at) if reset_at else observed_at + float(signals[f"x-codex-{name}-reset-after-seconds"]),
        })

    return windows


# rate limit headers of an account's last answer
OBSERVERS: dict[str, Callable[[dict[str, Any]], list[dict[str, Any]]]] = {
    "claude": read_claude_quota,
    "codex": read_codex_quota,
}


def is_outdated(account: dict[str, Any], now: float) -> bool:
    snapshot: dict[str, Any] | None = snapshots.get(account["auth_index"])
    if snapshot is None:
        return True

    aged: bool = now - snapshot["fetched_at"] > QUOTA_MAX_AGE

    return snapshot["observed"] or aged or is_reset(snapshot, now)  # a snapshot from headers stands only while `observe_quota` accepts them, then a fetch replaces it


def observe_quota(account: dict[str, Any], now: float) -> bool:
    quota: dict[str, Any] = account["quota"]
    if not quota["signals"]:
        return False

    # the account is spent outside cliproxyapi too; headers of an old answer miss that
    observed_at: float = datetime.datetime.fromisoformat(quota["observed_at"]).timestamp()
    if now - observed_at > QUOTA_MAX_AGE:
        return False

    signals: dict[str, str] = {name.lower(): value for name, value in quota["signals"].items()}

    windows: list[dict[str, Any]] = OBSERVERS[account["provider"]]({**quota, "signals": signals})
    snapshot: dict[str, Any] = {"pools": [{"name": None, "windows": windows}], "fetched_at": observed_at, "observed": True}

    # a lone `retry-after` carries no windows, headers past a reset describe the previous window
    if not windows or is_reset(snapshot, now):
        return False

    snapshots[account["auth_index"]] = snapshot

    return True


async def refresh_quota(account: dict[str, Any], started_at: float) -> None:
    try:
        pools: list[dict[str, Any]] = await FETCHERS[account["provider"]](account)
    except ACCOUNT_ERRORS as error:
        print_account_error(account, error=error)  # the last known quota stays and gets marked stale

        return

    snapshots[account["auth_index"]] = {"pools": pools, "fetched_at": started_at, "observed": False}


async def read_quotas(timeout: float) -> dict[str, list[dict[str, Any]]]:
    files, keys = await asyncio.gather(call_management(method="GET", path="/auth-files"), list_key_accounts())
    accounts: list[dict[str, Any]] = [account for account in files["files"] if not account["disabled"]] + keys

    now: float = time.time()

    for account in accounts:
        index: str = account["auth_index"]

        observed: bool = account["provider"] in OBSERVERS and observe_quota(account, now)

        if not observed and is_outdated(account, now) and now - attempted_at.get(index, 0) > QUOTA_MIN_AGE:
            attempted_at[index] = now
            refreshes[index] = asyncio.create_task(refresh_quota(account, now))

    pending: list[asyncio.Task[None]] = [refreshes[account["auth_index"]] for account in accounts if account["auth_index"] in refreshes]

    if pending:
        await asyncio.wait(pending, timeout=timeout)

    quotas: dict[str, list[dict[str, Any]]] = {}

    for account in accounts:
        snapshot: dict[str, Any] = snapshots.get(account["auth_index"], {"pools": [{"name": None, "windows": []}], "fetched_at": now})

        quotas.setdefault(account["provider"], []).append({
            "auth_index": account["auth_index"],
            "label": account["label"],  # cliproxyapi's name for any account; the email of an oauth one
            "pools": snapshot["pools"],
            "stale": snapshot["fetched_at"] < attempted_at.get(account["auth_index"], 0) or is_reset(snapshot, now),
        })

    return quotas


def uncloak_model(model_id: str) -> str:
    return model_id.removeprefix(CLOAK_PREFIX)[::-1] if model_id.startswith(CLOAK_PREFIX) else model_id


def normalize_model(model_id: str) -> str:
    return uncloak_model(model_id).removesuffix("[1m]")


def split_model(model_id: str) -> tuple[str, str]:
    name: str = uncloak_model(model_id)

    # every account but the claude one carries its provider as the model prefix
    provider, separator, model = name.partition("/")

    return (provider, model) if separator else ("claude", name)


def collect_labels(quotas: dict[str, list[dict[str, Any]]]) -> set[str]:
    return {account["label"] for accounts in quotas.values() for account in accounts}


async def read_catalog() -> list[dict[str, Any]]:
    headers: dict[str, str] = {"Authorization": f"Bearer {read_key('inference-key')}", "anthropic-version": "2023-06-01"}

    async with (
        aiohttp.ClientSession(timeout=CLIPROXYAPI_TIMEOUT) as client,
        client.get(f"{CLIPROXYAPI_URL}/v1/models", headers=headers) as answer,
    ):
        catalog: dict[str, Any] = await answer.json()

    models: list[dict[str, Any]] = catalog["data"]

    # an api key provider's prefix is no cliproxyapi channel: it has no definitions, its models carry their levels in the config
    api_keys: list[dict[str, Any]] = (await call_management(method="GET", path="/claude-api-key"))["claude-api-key"]
    api_key_models: dict[str, list[dict[str, Any]]] = {key["prefix"]: [{**model, "id": model["alias"] or model["name"]} for model in key["models"]] for key in api_keys}

    providers: list[str] = sorted({split_model(model["id"])[0] for model in models} - api_key_models.keys())

    # cliproxyapi's claude model list omits thinking support; read its full definitions
    definitions: list[dict[str, Any]] = await asyncio.gather(*(call_management(method="GET", path=f"/model-definitions/{provider}") for provider in providers))

    limits: dict[tuple[str, str], str] = {}
    for provider, entries in [*((provider, definition["models"]) for provider, definition in zip(providers, definitions, strict=True)), *api_key_models.items()]:
        for model in entries:
            levels: list[str] = [level for level in EFFORT_LEVELS if level in model.get("thinking", {}).get("levels", [])]
            if levels:
                limits[provider, model["id"]] = levels[-1]

    return [{**model, "max_effort_level": limits.get(split_model(model["id"]))} for model in models]


async def read_claude_lineup() -> list[str] | None:
    if claude_lineup and time.time() < claude_lineup["expires_at"]:
        return claude_lineup["models"]

    try:
        async with (
            aiohttp.ClientSession(timeout=aiohttp.ClientTimeout(total=PICKER_CATALOG_TIMEOUT), raise_for_status=True) as client,
            client.get(CLAUDE_CATALOG_URL) as answer,
        ):
            catalog: dict[str, Any] = await answer.json(content_type=None)

        selector: dict[str, Any] = catalog["surfaces"]["cc"]["model_selector_config"][0]

        models: list[str] = [model["id"] for model in selector["models"]]
        expires_at: float = datetime.datetime.fromisoformat(catalog["expires_at"]).timestamp()
    except (aiohttp.ClientError, TimeoutError, LookupError, ValueError):
        return None  # downloaded from claude's servers; the picker keeps cliproxyapi's order without it

    claude_lineup.update(models=models, expires_at=expires_at)

    return models


def order_models(*, catalog: list[dict[str, Any]], lineup: list[str] | None, quotas: dict[str, list[dict[str, Any]]]) -> list[dict[str, Any]]:
    claude: list[dict[str, Any]] = [model for model in catalog if split_model(model["id"])[0] == "claude"]
    if lineup is not None:
        # claude's own order; the claude models it hides stay hidden
        claude = sorted((model for model in claude if model["id"] in lineup), key=lambda model: lineup.index(model["id"]))

    others: list[dict[str, Any]] = [model for model in catalog if split_model(model["id"])[0] != "claude"]

    # a model's description takes a line per account, so a provider with many models and accounts would push the smaller ones off the first screen
    sizes: Counter[str] = Counter(split_model(model["id"])[0] for model in others)
    rows: dict[str, int] = {provider: count * max(len(quotas.get(provider, [])), 1) for provider, count in sizes.items()}

    # cliproxyapi interleaves providers; grouped, each keeps its own order
    return claude + sorted(others, key=lambda model: (rows[split_model(model["id"])[0]], split_model(model["id"])[0]))


def label_model(model: dict[str, Any]) -> str:
    provider, _ = split_model(model["id"])

    return model["display_name"] if provider == "claude" else f"{PROVIDER_NAMES.get(provider, provider.capitalize())} · {model['display_name']}"


def resolve_helper(provider: str, model: str) -> str | None:
    model_provider, model_name = split_model(model)
    if model_provider == "claude" and "haiku" in model_name:
        return HELPERS.get(provider)

    return None


def escalate_quick_check(payload: dict[str, Any]) -> web.Response:
    # a foreign reviewer reasons before it answers, which outlasts the first stage's budget; claude retries the empty answer five times before the second stage, a block goes there at once
    return web.json_response({
        "id": f"msg_{uuid.uuid4().hex}",
        "type": "message",
        "role": "assistant",
        "model": payload["model"],
        "content": [{"type": "text", "text": "<block>yes"}],
        "stop_reason": "stop_sequence",
        "stop_sequence": QUICK_CHECK_STOP,
        "usage": {"input_tokens": 0, "output_tokens": 0},
    })


def route_request(session: str, *, body: bytes, request_class: str | None) -> bytes | web.Response:
    payload: dict[str, Any] = json.loads(body)

    # the action under check comes from the answer to the session's latest request with tools; web search is an auxiliary request with a tool of its own
    if payload.get("tools") and request_class != "auxiliary":
        write_session(session, provider=split_model(payload["model"])[0])

        return body

    provider: str | None = sessions.get(session, {}).get("provider")
    if provider is None:
        return body

    # the check brings a prompt of its own; the user's text in claude's prompt never leads a block
    classifier: bool = any(block["text"].startswith(CLASSIFIER_PROMPT) for block in payload["system"])

    searching: bool = any(tool.get("type", "").startswith("web_search_") for tool in payload.get("tools", []))
    searcher: str | None = SEARCHERS.get(provider) if searching else None

    model: str | None = REVIEWERS.get(provider) if classifier else searcher or resolve_helper(provider, payload["model"])
    if model is None:
        return body

    if classifier and QUICK_CHECK_STOP in payload.get("stop_sequences", []):
        return escalate_quick_check(payload)

    return json.dumps({**payload, "model": model}).encode()


def record_session_account(request: web.Request, body: bytes, answer: aiohttp.ClientResponse) -> None:
    if request.path != "/v1/messages" or request.headers.get("X-Claude-Code-Request-Class") != "main" or answer.status != 200:
        return

    session: str = request.headers["X-Claude-Code-Session-Id"]
    model: str = normalize_model(json.loads(body)["model"])

    # cliproxyapi's trace id carries `<time>-<auth_index>-<request_id>`
    index: str = answer.headers["X-CPA-TRACE-ID"].split("-", 2)[1]
    accounts: dict[str, str] = sessions.get(session, {}).get("accounts", {})

    write_session(session, accounts=accounts | {model: index})


async def relay(request: web.Request) -> web.StreamResponse:
    # cliproxyapi sees the key only after the gateway has read the whole body, which lets anyone fill the gateway's memory with one huge body; check the key first
    # gatus checks `/healthz` without a key
    if request.path != "/healthz" and request.headers.get("Authorization") != f"Bearer {read_key('inference-key')}":
        raise web.HTTPUnauthorized

    body: bytes = await request.read()
    if request.path == "/v1/messages":
        # subagents share the session id but may use another provider
        session: str = request.headers["X-Claude-Code-Session-Id"]
        agent: str | None = request.headers.get("X-Claude-Code-Agent-Id")

        routed: bytes | web.Response = route_request(f"{session}/{agent}" if agent else session, body=body, request_class=request.headers.get("X-Claude-Code-Request-Class"))
        if isinstance(routed, web.Response):
            return routed

        body = routed

    headers: list[tuple[str, str]] = [(name, value) for name, value in request.headers.items() if name.lower() not in FRAMING_HEADERS]

    # claude hanging up cancels the handler, which closes the upstream connection
    # the body stays compressed, as its `content-encoding` says
    async with (
        aiohttp.ClientSession(auto_decompress=False, timeout=aiohttp.ClientTimeout(total=None)) as client,
        client.request(request.method, f"{CLIPROXYAPI_URL}{request.raw_path}", headers=headers, data=body) as answer,
    ):
        record_session_account(request, body, answer)

        response: web.StreamResponse = web.StreamResponse(
            status=answer.status,
            headers=[(name, value) for name, value in answer.headers.items() if name.lower() not in FRAMING_HEADERS],
        )

        await response.prepare(request)

        async for chunk in answer.content.iter_any():
            await response.write(chunk)

        await response.write_eof()

        return response


async def serve_quotas(request: web.Request) -> web.Response:
    if request.headers.get("Authorization") != f"Bearer {read_key('inference-key')}":
        raise web.HTTPUnauthorized

    quotas: dict[str, list[dict[str, Any]]] = await read_quotas(STATUS_LINE_QUOTA_TIMEOUT)

    # picker options append a context window suffix to the model id
    model_id: str = normalize_model(request.query["model"])

    provider, model = split_model(model_id)

    accounts: list[dict[str, Any]] = quotas.get(provider, [])
    index: str | None = sessions.get(request.query["session_id"], {}).get("accounts", {}).get(model_id)

    # until this session has used the model, show every account of its provider
    shown: list[dict[str, Any]] = [account for account in accounts if account["auth_index"] == index] or accounts

    # what is left of the status line; the label shrinks to fit it
    width: int = int(request.query["width"])

    return web.json_response(describe_quota(model, shown, collect_labels(quotas), width))


async def serve_model_picker(request: web.Request) -> web.Response:
    if request.headers.get("Authorization") != f"Bearer {read_key('inference-key')}":
        raise web.HTTPUnauthorized

    models, quotas, lineup = await asyncio.gather(read_catalog(), read_quotas(PICKER_QUOTA_TIMEOUT), read_claude_lineup())

    catalog: list[dict[str, Any]] = order_models(catalog=models, lineup=lineup, quotas=quotas)

    account_labels: set[str] = collect_labels(quotas)

    labels: list[str] = [label_model(model) for model in catalog]

    # a row is the padding, pointer, index, the longest label, the current model's checkmark and the gaps between them; claude puts its "Default (recommended)" row on top of these
    width: int = int(request.query["width"]) - max(map(len, labels)) - len(f"{len(catalog) + 1}.") - 12

    options: list[dict[str, str]] = []
    settings: dict[str, dict[str, str]] = {}
    for model, label in zip(catalog, labels, strict=True):
        provider, name = split_model(model["id"])

        # under its own id a foreign model gets its own effort in `modelSettings`, not the one of the disguise
        model_id: str = uncloak_model(model["id"])

        option: dict[str, str] = {
            "model": model_id,
            "label": label,
            "description": describe_quota(name, quotas.get(provider, []), account_labels, width),
        }

        if provider != "claude":
            option["behavesAs"] = BEHAVES_AS

        options.append(option)

        if model["max_effort_level"] is not None:
            settings[option["model"]] = {"maxEffortLevel": model["max_effort_level"]}

    # the built-in rows would repeat the claude models of the catalog
    return web.json_response({"modelPicker": {"replaceBuiltInOptions": True, "options": options}, "modelSettings": settings})


def main() -> None:
    application: web.Application = web.Application(client_max_size=0)  # prompts with images outgrow the default megabyte

    application.add_routes([
        web.get("/model-picker", serve_model_picker),
        web.get("/quotas", serve_quotas),
        web.route("*", "/{path:.*}", relay),
    ])

    web.run_app(application, host=HOST, port=PORT, handler_cancellation=True)


if __name__ == "__main__":
    main()
