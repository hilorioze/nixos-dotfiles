import asyncio
import datetime
import hmac
import os
import time
from collections.abc import Callable
from typing import Any

from aiohttp import web
from cliproxyapi_accounts import (
    ACCOUNT_ERRORS,
    FETCHERS,
    call_management,
    format_window_length,
    print_account_error,
    read_key,
)
from cliproxyapi_format import format_claude_plan, measure_part

HOST: str = os.environ["CLIPROXYAPI_QUOTAS_HOST"]
PORT: int = int(os.environ["CLIPROXYAPI_QUOTAS_PORT"])

QUOTA_MIN_AGE: float = 30  # status lines ask many times per turn
QUOTA_MAX_AGE: float = 300  # the subscriptions are spent outside cliproxyapi too

refreshes: dict[str, asyncio.Task[None]] = {}

attempted_at: dict[str, float] = {}
snapshots: dict[str, dict[str, Any]] = {}


def is_reset(snapshot: dict[str, Any], *, now: float) -> bool:
    resets: list[float | None] = [window["resets_at"] for pool in snapshot["pools"] for window in pool["windows"]]

    return any(reset_at is not None and reset_at < now for reset_at in resets)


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


def is_outdated(account: dict[str, Any], *, now: float) -> bool:
    snapshot: dict[str, Any] | None = snapshots.get(account["auth_index"])
    if snapshot is None:
        return True

    aged: bool = now - snapshot["fetched_at"] > QUOTA_MAX_AGE

    return snapshot["observed"] or aged or is_reset(snapshot, now=now)  # a snapshot from headers stands only while `observe_quota` accepts them, then a fetch replaces it


def observe_quota(account: dict[str, Any], *, now: float) -> bool:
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
    if not windows or is_reset(snapshot, now=now):
        return False

    snapshots[account["auth_index"]] = snapshot

    return True


async def refresh_quota(account: dict[str, Any], *, started_at: float) -> None:
    try:
        pools: list[dict[str, Any]] = await FETCHERS[account["provider"]](account)
    except ACCOUNT_ERRORS as error:
        print_account_error(account, error=error)  # the last known quota stays and gets marked stale

        return

    snapshots[account["auth_index"]] = {"pools": pools, "fetched_at": started_at, "observed": False}


async def read_quotas(timeout: float) -> dict[str, list[dict[str, Any]]]:
    files: list[dict[str, Any]] = (await call_management(method="GET", version=8, path="/credentials"))["files"]  # only v8 includes claude plans
    accounts: list[dict[str, Any]] = [account for account in files if not account["disabled"]]

    now: float = time.time()

    for account in accounts:
        index: str = account["auth_index"]

        observed: bool = account["provider"] in OBSERVERS and observe_quota(account, now=now)

        if not observed and is_outdated(account, now=now) and now - attempted_at.get(index, 0) > QUOTA_MIN_AGE:
            attempted_at[index] = now
            refreshes[index] = asyncio.create_task(refresh_quota(account, started_at=now))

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
            "stale": snapshot["fetched_at"] < attempted_at.get(account["auth_index"], 0) or is_reset(snapshot, now=now),
        })

    return quotas


def name_variant(account: dict[str, Any], *, accounts: list[dict[str, Any]]) -> str:
    if account["provider"] == "claude":
        return format_claude_plan(account.get("organization_type") or account.get("rate_limit_tier"))

    token: dict[str, str] = account.get("id_token", {})
    plan: str = token.get("plan_type", "unknown")
    workspace: str | None = token.get("chatgpt_account_id")
    if not workspace:
        return plan

    # one email can have the same plan in several workspaces
    workspaces: set[str] = set()
    for other in accounts:
        if other["provider"] != account["provider"] or other["label"] != account["label"]:
            continue

        claims: dict[str, str] = other.get("id_token", {})
        if claims.get("plan_type") == token.get("plan_type") and "chatgpt_account_id" in claims:
            workspaces.add(claims["chatgpt_account_id"])

    if len(workspaces) == 1:
        return plan

    return f"{plan} {workspace[: measure_part(workspace, parts=workspaces)]}"


async def serve_quotas(request: web.Request) -> web.Response:
    key: str = request.headers.get("Authorization", "").removeprefix("Bearer ")
    keys: list[str] = [*(await call_management(method="GET", path="/api-keys"))["api-keys"], read_key("management-key")]

    # cliproxyapi's clients and admins see what is left of the subscriptions behind it
    if not any(hmac.compare_digest(key, known) for known in keys):
        raise web.HTTPUnauthorized

    return web.json_response(await read_quotas(float(request.query["timeout"])))


def main() -> None:
    application: web.Application = web.Application()

    application.add_routes([web.get("/quotas", serve_quotas)])

    web.run_app(application, host=HOST, port=PORT)


if __name__ == "__main__":
    main()
