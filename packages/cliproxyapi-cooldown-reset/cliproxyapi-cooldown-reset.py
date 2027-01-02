import asyncio
import sys
from collections.abc import Callable, Coroutine
from typing import Any

from cliproxyapi_accounts import (
    ACCOUNT_ERRORS,
    call_management,
    fetch_codex_usage,
    print_account_error,
)

POLL_INTERVAL: float = 60

cooling_disabled: set[str] = set()  # cliproxyapi lists no `disable_cooling` and rewrites the auth file on every patch; patch each account once


def has_quota_cooldown(account: dict[str, Any]) -> bool:
    cooldowns: list[dict[str, Any]] = account["cooldowns"] or []

    # shared usage does not establish recovery from model-level rate limits
    return any(cooldown["scope"] == "credential" and cooldown["reason"] == "credential_quota" and cooldown["remaining_seconds"] > 0 for cooldown in cooldowns)


def check_codex_limit(limit: dict[str, Any]) -> bool:
    windows: list[dict[str, Any]] = [window for key in ("primary_window", "secondary_window") if (window := limit.get(key)) is not None]

    return limit["allowed"] and not limit["limit_reached"] and all(window["used_percent"] < 100 for window in windows)


async def check_codex_quota(account: dict[str, Any]) -> bool:
    usage: dict[str, Any] = await fetch_codex_usage(account)
    shared: dict[str, Any] | None = usage["rate_limit"]
    if not shared:
        return False

    limits: list[dict[str, Any]] = [shared]
    if code_review := usage.get("code_review_rate_limit"):
        limits.append(code_review)

    for additional in usage.get("additional_rate_limits") or []:
        if limit := additional.get("rate_limit"):
            limits.append(limit)

    return all(check_codex_limit(limit) for limit in limits)


CHECKERS: dict[str, Callable[[dict[str, Any]], Coroutine[Any, Any, bool]]] = {
    "codex": check_codex_quota,
}


async def disable_cooling(account: dict[str, Any]) -> None:
    await call_management(method="PATCH", path="/credentials/fields", payload={"name": account["name"], "disable_cooling": True})

    cooling_disabled.add(account["name"])
    print(f"{account['provider']} {account['label']}: disabled cooling", file=sys.stderr)


# every request reaches anthropic, so the first one after a banked or early reset is served; a spent account costs one fast 429 before cliproxyapi falls over to the next one
async def disable_claude_cooling(accounts: list[dict[str, Any]]) -> None:
    for account in accounts:
        if account["provider"] != "claude" or account["name"] in cooling_disabled:
            continue

        try:
            await disable_cooling(account)
        except ACCOUNT_ERRORS as error:
            print_account_error(account, error=error)


async def clear_stale_cooldowns(accounts: list[dict[str, Any]]) -> None:
    for account in accounts:
        if not has_quota_cooldown(account):
            continue

        checker: Callable[[dict[str, Any]], Coroutine[Any, Any, bool]] | None = CHECKERS.get(account["provider"])
        if checker is None:
            continue

        try:
            if not await checker(account):
                continue

            # the management reset clears every model cooldown of the selected account
            result: dict[str, Any] = await call_management(method="POST", path="/routing/cooldown/reset", payload={"auth_index": account["auth_index"]})
            models: str = ", ".join(result["models"])
            print(f"{account['provider']} {account['label']}: reset cooldowns ({models})", file=sys.stderr)
        except ACCOUNT_ERRORS as error:
            print_account_error(account, error=error)


async def poll() -> None:
    listing: dict[str, Any] = await call_management(method="GET", path="/credentials")
    accounts: list[dict[str, Any]] = [account for account in listing["files"] if not account["disabled"]]

    await disable_claude_cooling(accounts)
    await clear_stale_cooldowns(accounts)


async def run() -> None:
    while True:
        try:
            await poll()
        except ACCOUNT_ERRORS as error:
            print(f"poll failed: {error}", file=sys.stderr)

        await asyncio.sleep(POLL_INTERVAL)


def main() -> None:
    asyncio.run(run())


if __name__ == "__main__":
    main()
