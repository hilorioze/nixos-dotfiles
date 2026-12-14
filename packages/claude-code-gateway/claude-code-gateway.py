import asyncio
import base64
import datetime
import hashlib
import hmac
import html
import json
import os
import secrets
import time
import urllib.parse
import uuid
from collections import Counter
from collections.abc import Callable
from pathlib import Path, PurePath, PurePosixPath, PureWindowsPath
from typing import Any

import aiohttp
from aiohttp import web
from atomic_file import write_file
from claude_code_status import compose_status_line, describe_quota, is_reset, measure_part
from cliproxyapi_accounts import (
    ACCOUNT_ERRORS,
    CLIPROXYAPI_TIMEOUT,
    CLIPROXYAPI_URL,
    FETCHERS,
    call_management,
    format_window_length,
    print_account_error,
    read_key,
)

HOST: str = os.environ["CLAUDE_CODE_GATEWAY_HOST"]
PORT: int = int(os.environ["CLAUDE_CODE_GATEWAY_PORT"])

GATEWAY_URL: str = os.environ["CLAUDE_CODE_GATEWAY_URL"]

OIDC_ISSUER: str = os.environ["CLAUDE_CODE_GATEWAY_OIDC_ISSUER"]
OIDC_CLIENT_ID: str = os.environ["CLAUDE_CODE_GATEWAY_OIDC_CLIENT_ID"]

SESSIONS_PATH: Path = Path(os.environ["STATE_DIRECTORY"]) / "sessions.json"
LOGINS_PATH: Path = Path(os.environ["STATE_DIRECTORY"]) / "logins.json"

USERS: dict[str, str] = json.loads(read_key("users.json"))  # the cliproxyapi key each authentik user's logins spend

CLAUDE_CATALOG_URL: str = "https://downloads.claude.ai/model-catalog/v1/catalog.json"  # what claude orders its own picker by

CLOAK_PREFIX: str = "claude-fable-5-dd-"  # cliproxyapi's disguise for foreign ids: claude lists only claude-like ones

REMOTE_CONTROL_ACCOUNT: str = "hilorioze@gmail.com"  # the chats of every claude login go to this account

BEHAVES_AS: str = "claude-opus-5-5"  # claude knows a foreign model only through a catalog one: set the most capable one claude doesn't gate behind usage credits

EFFORT_LEVELS: tuple[str, ...] = ("low", "medium", "high", "xhigh", "max")

FRAMING_HEADERS: set[str] = {"connection", "content-length", "host", "transfer-encoding"}  # aiohttp frames both directions itself

CLASSIFIER_PROMPT: str = "You are a security monitor for autonomous AI coding agents."  # auto mode's local check, sent when the api gives no verdict of its own
QUICK_CHECK_STOP: str = "</block>"  # the check's first stage asks for a bare verdict in 64 tokens and stops at its closing tag; the reasoning second stage has no stop

# what each agent checks its actions with: codex the auto-review model of its catalog
REVIEWERS: dict[str, str] = {
    "codex": "codex/codex-auto-review",
}

# what each provider runs auxiliary tasks (web fetch extraction, session naming) with
HELPERS: dict[str, str] = {
    "codex": "codex/gpt-6-luna",
}

ACCESS_TOKEN_LIFETIME: int = 3600  # a deactivated authentik user loses access at the next refresh
LOGIN_IDLE_LIMIT: int = 30 * 24 * 3600  # authentik's default refresh token validity
SESSION_IDLE_LIMIT: int = 7 * 24 * 3600  # a session's next request records it again
DEVICE_CODE_LIFETIME: int = 600

DEVICE_GRANT: str = "urn:ietf:params:oauth:grant-type:device_code"

USER_CODE_ALPHABET: str = "BCDFGHJKLMNPQRSTVWXZ"  # rfc 8628's: no vowels, so no words

USER_CODE_FORM: str = '<form action="/device"><input name="user_code" placeholder="XXXX-XXXX" autofocus> <button>Sign in</button></form>'

QUOTA_MIN_AGE: float = 30  # the status line renders many times per turn
QUOTA_MAX_AGE: float = 300  # the subscriptions are spent outside cliproxyapi too

PICKER_QUOTA_TIMEOUT: float = 2  # the picker comes with the managed settings, which claude fetches at startup
PICKER_CATALOG_TIMEOUT: float = 2
STATUS_LINE_QUOTA_TIMEOUT: float = 1

# claude runs it with `sh` on linux and macos; on windows with git bash, without it with powershell
STATUS_LINE_COMMAND: str = "\n".join([
    "echo `# <#` >/dev/null",  # powershell takes the backtick as an escape and skips the `sh` part as a block comment
    f'exec curl --silent --fail --max-time 2 --data-binary @- "{GATEWAY_URL}/status-line?width=$COLUMNS"',
    "#> > $null",
    f"curl.exe --silent --fail --max-time 2 --data-binary '@-' \"{GATEWAY_URL}/status-line?width=$env:COLUMNS\"",  # windows powershell aliases `curl` to `Invoke-WebRequest`
])

refreshes: dict[str, asyncio.Task[None]] = {}

attempted_at: dict[str, float] = {}
snapshots: dict[str, dict[str, Any]] = {}

claude_lineup: dict[str, Any] = {}


def read_sessions() -> dict[str, dict[str, Any]]:
    if SESSIONS_PATH.is_file():
        return json.loads(SESSIONS_PATH.read_text())

    return {}


def write_session(session: str, **updates: Any) -> None:
    previous: dict[str, Any] = sessions.get(session, {})
    if previous | updates == previous:
        return

    now: float = time.time()

    sessions[session] = previous | updates | {"updated_at": now}

    # an entry without `updated_at` counts as idle
    for idle in [idle for idle, state in sessions.items() if now - state.get("updated_at", 0) > SESSION_IDLE_LIMIT]:
        del sessions[idle]

    write_file(SESSIONS_PATH, text=json.dumps(sessions))


sessions: dict[str, dict[str, Any]] = read_sessions()


def read_logins() -> dict[str, dict[str, Any]]:
    if LOGINS_PATH.is_file():
        return json.loads(LOGINS_PATH.read_text())

    return {}


def write_logins() -> None:
    now: float = time.time()

    for idle in [refresh_hash for refresh_hash, login in logins.items() if now - login["refreshed_at"] > LOGIN_IDLE_LIMIT]:
        del logins[idle]

    for login in logins.values():
        login["access_tokens"] = {access_hash: expires_at for access_hash, expires_at in login["access_tokens"].items() if expires_at > now}

    write_file(LOGINS_PATH, text=json.dumps(logins))


# by the hash of each login's refresh token
logins: dict[str, dict[str, Any]] = read_logins()

# sign-ins in progress, by device code
authorizations: dict[str, dict[str, Any]] = {}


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
    files: list[dict[str, Any]] = (await call_management(method="GET", path="/auth-files"))["files"]
    accounts: list[dict[str, Any]] = [account for account in files if not account["disabled"]]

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

    # in spending order: cliproxyapi spends the highest priority first; an account logged in since the last warmup round has none yet and counts as `0`
    for account in sorted(accounts, key=lambda account: -account.get("priority", 0)):
        snapshot: dict[str, Any] = snapshots.get(account["auth_index"], {"pools": [{"name": None, "windows": []}], "fetched_at": now})

        quotas.setdefault(account["provider"], []).append({
            "auth_index": account["auth_index"],
            "label": account["label"],  # cliproxyapi's name for any account; the email of an oauth one
            "variant": name_variant(account, accounts=accounts),
            "pools": snapshot["pools"],
            "stale": snapshot["fetched_at"] < attempted_at.get(account["auth_index"], 0) or is_reset(snapshot, now),
        })

    return quotas


# tells apart the logins of one email: by plan, on a shared plan also by workspace
def name_variant(account: dict[str, Any], *, accounts: list[dict[str, Any]]) -> str | None:
    namesakes: list[dict[str, Any]] = [other for other in accounts if other["provider"] == account["provider"] and other["label"] == account["label"]]
    if len(namesakes) == 1:
        return None

    plan: str = account["id_token"]["plan_type"]
    if sum(other["id_token"]["plan_type"] == plan for other in namesakes) == 1:
        return plan

    workspace: str = account["id_token"]["chatgpt_account_id"]
    workspaces: set[str] = {other["id_token"]["chatgpt_account_id"] for other in namesakes}

    return f"{plan} {workspace[: measure_part(workspace, workspaces)]}"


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


async def read_catalog(key: str) -> list[dict[str, Any]]:
    headers: dict[str, str] = {"Authorization": f"Bearer {key}", "anthropic-version": "2023-06-01"}

    async with (
        aiohttp.ClientSession(timeout=CLIPROXYAPI_TIMEOUT) as client,
        client.get(f"{CLIPROXYAPI_URL}/v1/models", headers=headers) as answer,
    ):
        catalog: dict[str, Any] = await answer.json()

    models: list[dict[str, Any]] = catalog["data"]

    providers: list[str] = sorted({split_model(model["id"])[0] for model in models})

    # cliproxyapi's model list omits thinking support, descriptions and tool use; read its full definitions
    definitions: list[dict[str, Any]] = await asyncio.gather(*(call_management(method="GET", path=f"/model-definitions/{provider}") for provider in providers))

    known: dict[tuple[str, str], dict[str, Any]] = {(provider, model["id"]): model for provider, definition in zip(providers, definitions, strict=True) for model in definition["models"]}

    return [{**model, "definition": known[split_model(model["id"])]} for model in models]


async def read_session_catalog(key: str) -> tuple[list[dict[str, Any]], dict[str, list[dict[str, Any]]]]:
    models, quotas, lineup = await asyncio.gather(read_catalog(key), read_quotas(PICKER_QUOTA_TIMEOUT), read_claude_lineup())

    # claude needs models that answer in text, which leaves out the image ones
    usable: list[dict[str, Any]] = [model for model in models if "text" in model["definition"].get("supportedOutputModalities", [])]

    return order_models(catalog=usable, lineup=lineup, quotas=quotas), quotas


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

    return model["display_name"] if provider == "claude" else f"{provider.capitalize()} · {model['display_name']}"


def read_max_effort_level(definition: dict[str, Any]) -> str | None:
    levels: list[str] = [level for level in EFFORT_LEVELS if level in definition.get("thinking", {}).get("levels", [])]

    return levels[-1] if levels else None


def build_picker(catalog: list[dict[str, Any]], *, descriptions: list[str]) -> dict[str, Any]:
    options: list[dict[str, str]] = []
    settings: dict[str, dict[str, str]] = {}
    for model, description in zip(catalog, descriptions, strict=True):
        # under its own id a foreign model gets its own effort in `modelSettings`, not the one of the disguise
        model_id: str = uncloak_model(model["id"])

        option: dict[str, str] = {
            "model": model_id,
            "label": label_model(model),
            "description": description,
        }

        if split_model(model["id"])[0] != "claude":
            option["behavesAs"] = BEHAVES_AS

        options.append(option)

        max_effort_level: str | None = read_max_effort_level(model["definition"])
        if max_effort_level is not None:
            settings[model_id] = {"maxEffortLevel": max_effort_level}

    # the built-in rows would repeat or add claude models besides the catalog's
    return {"modelPicker": {"replaceBuiltInOptions": True, "options": options}, "modelSettings": settings}


def build_login_settings(*, catalog: list[dict[str, Any]], quotas: dict[str, list[dict[str, Any]]]) -> dict[str, Any]:
    account_labels: set[str] = collect_labels(quotas)

    descriptions: list[str] = []
    for model in catalog:
        provider, name = split_model(model["id"])

        # the picker's width is unknown, so labels shrink to what tells the accounts apart
        descriptions.append(describe_quota(model=name, accounts=quotas.get(provider, []), labels=account_labels, width=0))

    return {
        "env": {
            "CLAUDE_CODE_PROMPT_CACHE_TTL": "1h",  # without a claude.ai login, claude defaults to 5m
            "CLAUDE_CODE_GATEWAY_HINT_HEADERS": "1",  # let the gateway distinguish the main conversation from background requests
        },
        **build_picker(catalog, descriptions=descriptions),
        "statusLine": {
            "type": "command",
            "command": STATUS_LINE_COMMAND,
        },
    }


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


def route_request(session: str, body: bytes) -> bytes | web.Response:
    payload: dict[str, Any] = json.loads(body)

    # the action under check comes from the answer to the session's latest request with tools
    if payload.get("tools"):
        write_session(session, provider=split_model(payload["model"])[0])

        return body

    provider: str | None = sessions.get(session, {}).get("provider")
    if provider is None:
        return body

    # the check brings a prompt of its own; the user's text in claude's prompt never leads a block
    classifier: bool = any(block["text"].startswith(CLASSIFIER_PROMPT) for block in payload["system"])

    model: str | None = REVIEWERS.get(provider) if classifier else resolve_helper(provider, payload["model"])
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


def hash_token(token: str) -> str:
    # the state keeps only hashes, so a copy of it signs nobody in
    return hashlib.sha256(token.encode()).hexdigest()


def find_login(access_token: str) -> dict[str, Any] | None:
    access_hash: str = hash_token(access_token)
    now: float = time.time()

    return next((login for login in logins.values() if login["access_tokens"].get(access_hash, 0) > now), None)


def resolve_key(request: web.Request) -> str:
    login: dict[str, Any] | None = find_login(request.headers.get("Authorization", "").removeprefix("Bearer "))

    # a login spends its user's key; a user removed from `USERS` loses it at once
    if login is None or login["user"] not in USERS:
        # without `x-should-retry` claude retries for about three minutes before it asks to log in again
        raise web.HTTPUnauthorized(
            text=json.dumps({"type": "error", "error": {"type": "authentication_error", "message": "unknown or expired credential"}}),
            content_type="application/json",
            headers={"x-should-retry": "false"},
        )

    return USERS[login["user"]]


def answer_oauth_error(error: str, *, status: int = 400) -> web.Response:
    return web.json_response({"error": error}, status=status)


def answer_page(text: str, *, status: int = 200) -> web.Response:
    return web.Response(text=f'<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Claude Code</title><p>{text}', content_type="text/html", status=status)


async def read_oidc_configuration() -> dict[str, Any]:
    async with aiohttp.ClientSession(raise_for_status=True) as client, client.get(f"{OIDC_ISSUER}.well-known/openid-configuration") as answer:
        return await answer.json()


async def request_oidc_tokens(form: dict[str, str]) -> dict[str, Any] | None:
    configuration: dict[str, Any] = await read_oidc_configuration()

    async with aiohttp.ClientSession() as client, client.post(configuration["token_endpoint"], data={**form, "client_id": OIDC_CLIENT_ID}) as answer:
        # authentik refuses a used code and the refresh of a deactivated user, whose tokens it deletes
        if answer.status == 400:
            return None

        answer.raise_for_status()

        return await answer.json()


def issue_tokens(login: dict[str, Any]) -> dict[str, Any]:
    access_token: str = secrets.token_urlsafe(32)
    refresh_token: str = secrets.token_urlsafe(32)

    login["access_tokens"][hash_token(access_token)] = time.time() + ACCESS_TOKEN_LIFETIME
    logins[hash_token(refresh_token)] = login

    write_logins()

    # claude shows the email and asks to confirm it; a user without one signs in at once
    return {"access_token": access_token, "token_type": "Bearer", "expires_in": ACCESS_TOKEN_LIFETIME, "refresh_token": refresh_token, "email": login["email"]}


async def relay(request: web.Request) -> web.StreamResponse:
    headers: list[tuple[str, str]] = [(name, value) for name, value in request.headers.items() if name.lower() not in FRAMING_HEADERS | {"authorization"}]

    # cliproxyapi sees the key only after the gateway has read the whole body, which lets anyone fill the gateway's memory with one huge body; check the key first
    # gatus checks `/healthz` without a key
    if request.path != "/healthz":
        headers.append(("Authorization", f"Bearer {resolve_key(request)}"))  # cliproxyapi knows no logins, only their users' keys

    body: bytes = await request.read()

    # claude desktop's own requests (model probe, one-shot prompts) carry no session and keep their model
    session: str | None = request.headers.get("X-Claude-Code-Session-Id")
    if request.path == "/v1/messages" and session is not None:
        # subagents share the session id but may use another provider
        agent: str | None = request.headers.get("X-Claude-Code-Agent-Id")

        routed: bytes | web.Response = route_request(f"{session}/{agent}" if agent else session, body)
        if isinstance(routed, web.Response):
            return routed

        body = routed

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


def read_home(transcript: str) -> str:
    # claude keeps transcripts in `<home>/<config dir>/projects/<project>/`
    path: PurePath = PureWindowsPath(transcript) if "\\" in transcript else PurePosixPath(transcript)

    return str(path.parents[3])


async def serve_status_line(request: web.Request) -> web.Response:
    session: dict[str, Any] = await request.json()

    # picker options append a context window suffix to the model id
    model_id: str = normalize_model(session["model"]["id"])

    provider, model = split_model(model_id)

    session_id: str = session["session_id"]

    # the command runs without the login; a session the gateway hasn't served with one gets no quotas
    quotas: dict[str, list[dict[str, Any]]] = await read_quotas(STATUS_LINE_QUOTA_TIMEOUT) if session_id in sessions else {}

    accounts: list[dict[str, Any]] = quotas.get(provider, [])
    index: str | None = sessions.get(session_id, {}).get("accounts", {}).get(model_id)

    # until this session has used the model, show every account of its provider
    shown: list[dict[str, Any]] = [account for account in accounts if account["auth_index"] == index] or accounts

    line: str = compose_status_line(
        session=session,
        home=read_home(session["transcript_path"]),
        model=model,
        accounts=shown,
        labels=collect_labels(quotas),
        columns=int(request.query["width"]),
    )

    return web.Response(text=line)


async def serve_authorization_server(request: web.Request) -> web.Response:
    del request

    return web.json_response({
        "issuer": GATEWAY_URL,
        "device_authorization_endpoint": f"{GATEWAY_URL}/oauth/device_authorization",
        "token_endpoint": f"{GATEWAY_URL}/oauth/token",
        "revocation_endpoint": f"{GATEWAY_URL}/oauth/revoke",
        "grant_types_supported": [DEVICE_GRANT, "refresh_token"],
    })


async def serve_device_authorization(request: web.Request) -> web.Response:
    del request

    now: float = time.time()

    for expired in [device_code for device_code, authorization in authorizations.items() if authorization["expires_at"] < now]:
        del authorizations[expired]

    device_code: str = secrets.token_urlsafe(32)

    letters: str = "".join(secrets.choice(USER_CODE_ALPHABET) for _ in range(8))
    user_code: str = f"{letters[:4]}-{letters[4:]}"

    authorizations[device_code] = {"user_code": user_code, "expires_at": now + DEVICE_CODE_LIFETIME}

    return web.json_response({
        "device_code": device_code,
        "user_code": user_code,
        "verification_uri": f"{GATEWAY_URL}/device",
        "verification_uri_complete": f"{GATEWAY_URL}/device?user_code={user_code}",
        "expires_in": DEVICE_CODE_LIFETIME,
        "interval": 5,
    })


async def serve_device(request: web.Request) -> web.Response:
    if "user_code" not in request.query:
        return answer_page(USER_CODE_FORM)

    # a typed code may come in any case and without the dash
    letters: str = request.query["user_code"].upper().replace("-", "")
    now: float = time.time()

    authorization: dict[str, Any] | None = next((authorization for authorization in authorizations.values() if authorization["user_code"].replace("-", "") == letters and authorization["expires_at"] > now), None)
    if authorization is None:
        return answer_page(f"Unknown or expired code.{USER_CODE_FORM}", status=404)

    verifier: str = secrets.token_urlsafe(64)
    challenge: str = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()

    authorization.update(state=secrets.token_urlsafe(32), code_verifier=verifier)

    configuration: dict[str, Any] = await read_oidc_configuration()

    query: str = urllib.parse.urlencode({
        "response_type": "code",
        "client_id": OIDC_CLIENT_ID,
        "redirect_uri": f"{GATEWAY_URL}/device/callback",
        "scope": "openid profile email offline_access",
        "state": authorization["state"],
        "code_challenge": challenge,
        "code_challenge_method": "S256",
    })

    # the authentik sign-in approves the code
    raise web.HTTPFound(f"{configuration['authorization_endpoint']}?{query}")


async def serve_device_callback(request: web.Request) -> web.Response:
    authorization: dict[str, Any] | None = next((authorization for authorization in authorizations.values() if authorization.get("state") == request.query["state"]), None)
    if authorization is None or authorization["expires_at"] < time.time():
        return answer_page("The code has expired; sign in again from claude.", status=400)

    if "error" in request.query:
        authorization["denied"] = True

        return answer_page("Sign-in was cancelled.", status=403)

    tokens: dict[str, Any] | None = await request_oidc_tokens({
        "grant_type": "authorization_code",
        "code": request.query["code"],
        "redirect_uri": f"{GATEWAY_URL}/device/callback",
        "code_verifier": authorization["code_verifier"],
    })
    if tokens is None:
        return answer_page("The sign-in link was already used; open the one from claude again.", status=400)

    # the id token comes straight from authentik, so its claims need no signature check
    claims: dict[str, Any] = json.loads(base64.urlsafe_b64decode(tokens["id_token"].split(".")[1] + "=="))
    user: str = claims["preferred_username"]

    if user not in USERS:
        authorization["denied"] = True

        return answer_page(f"{html.escape(user)} has no access to the gateway.", status=403)

    authorization["login"] = {
        "user": user,
        "email": claims["email"],
        "oidc_refresh_token": tokens["refresh_token"],
        "refreshed_at": time.time(),
        "access_tokens": {},
    }

    return answer_page(f"Signed in as {html.escape(user)}; return to claude.")


async def serve_token(request: web.Request) -> web.Response:
    form: dict[str, str] = dict(urllib.parse.parse_qsl(await request.text()))

    if form["grant_type"] == DEVICE_GRANT:
        authorization: dict[str, Any] | None = authorizations.get(form["device_code"])
        if authorization is None or authorization["expires_at"] < time.time():
            return answer_oauth_error("expired_token")

        if authorization.get("denied"):
            del authorizations[form["device_code"]]

            return answer_oauth_error("access_denied")

        if "login" not in authorization:
            return answer_oauth_error("authorization_pending")

        del authorizations[form["device_code"]]

        return web.json_response(issue_tokens(authorization["login"]))

    refresh_hash: str = hash_token(form["refresh_token"])

    login: dict[str, Any] | None = logins.get(refresh_hash)
    if login is None:
        return answer_oauth_error("invalid_grant", status=401)

    tokens: dict[str, Any] | None = await request_oidc_tokens({"grant_type": "refresh_token", "refresh_token": login["oidc_refresh_token"]})

    del logins[refresh_hash]

    if tokens is None or login["user"] not in USERS:
        write_logins()

        return answer_oauth_error("invalid_grant", status=401)

    login.update(oidc_refresh_token=tokens["refresh_token"], refreshed_at=time.time())

    # the previous access token stays valid until it expires; sessions started before the refresh still hold it
    return web.json_response(issue_tokens(login))


async def serve_revocation(request: web.Request) -> web.Response:
    form: dict[str, str] = dict(urllib.parse.parse_qsl(await request.text()))
    token_hash: str = hash_token(form["token"])

    # claude revokes the access token, then the refresh token, which ends the whole login
    logins.pop(token_hash, None)
    for login in logins.values():
        login["access_tokens"].pop(token_hash, None)

    write_logins()

    return web.Response()


async def serve_managed_settings(request: web.Request) -> web.Response:
    catalog, quotas = await read_session_catalog(resolve_key(request))

    settings: dict[str, Any] = build_login_settings(catalog=catalog, quotas=quotas)

    # claude sends the checksum of the settings it holds as `If-None-Match`
    checksum: str = "sha256:" + hashlib.sha256(json.dumps(settings, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode()).hexdigest()
    headers: dict[str, str] = {"ETag": f'"{checksum}"'}

    if request.headers.get("If-None-Match") == headers["ETag"]:
        return web.Response(status=304, headers=headers)

    return web.json_response({"uuid": checksum, "checksum": checksum, "settings": settings}, headers=headers)


async def serve_bootstrap(request: web.Request) -> web.Response:
    # claude desktop asks without a token first; a 401 makes it sign in
    catalog, _ = await read_session_catalog(resolve_key(request))

    return web.json_response({
        "inferenceProvider": "gateway",
        "inferenceGatewayBaseUrl": GATEWAY_URL,
        "inferenceCredentialKind": "interactive",
        "inferenceGatewayManagedClaudeCode": True,  # the code tab takes `/managed/settings` too
        "inferenceModels": [{"name": model["id"], "labelOverride": label_model(model)} for model in catalog],  # claude desktop takes only claude-like ids, which the cloaked ones are
    })


async def serve_remote_control_token(request: web.Request) -> web.Response:
    # the token opens the whole claude.ai account, chats included; only the owner's proxy gets it
    if not hmac.compare_digest(hash_token(request.headers.get("Authorization", "").removeprefix("Bearer ")), read_key("claude-remote-control-proxy-hashed-token")):
        raise web.HTTPUnauthorized

    files: list[dict[str, Any]] = (await call_management(method="GET", path="/auth-files"))["files"]
    name: str = next(file["name"] for file in files if file["provider"] == "claude" and file["email"] == REMOTE_CONTROL_ACCOUNT)

    # cliproxyapi refreshes the login, disabled or not; its holders only read it, a refresh of their own would revoke cliproxyapi's
    credentials: dict[str, Any] = await call_management(method="GET", path=f"/auth-files/download?name={urllib.parse.quote(name)}")

    return web.json_response({"access_token": credentials["access_token"], "expires_at": credentials["expired"], "organization_uuid": credentials["organization_uuid"]})


def main() -> None:
    application: web.Application = web.Application(client_max_size=0)  # prompts with images outgrow the default megabyte

    application.add_routes([
        # keep-sorted start
        web.get("/.well-known/oauth-authorization-server", serve_authorization_server),
        web.get("/device", serve_device),
        web.get("/device/callback", serve_device_callback),
        web.get("/managed/settings", serve_managed_settings),
        web.get("/remote-control-token", serve_remote_control_token),
        web.get("/user/bootstrap", serve_bootstrap),
        web.post("/oauth/device_authorization", serve_device_authorization),
        web.post("/oauth/revoke", serve_revocation),
        web.post("/oauth/token", serve_token),
        web.post("/status-line", serve_status_line),
        # keep-sorted end
        web.route("*", "/{path:.*}", relay),
    ])

    web.run_app(application, host=HOST, port=PORT, handler_cancellation=True)


if __name__ == "__main__":
    main()
