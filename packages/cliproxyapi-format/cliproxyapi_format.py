import os
import re
import time
from typing import Any

CLOAK_PREFIX: str = "claude-fable-5-dd-"  # cliproxyapi's disguise for foreign ids: claude lists only claude-like ones


def match_pools(*, model: str, pools: list[dict[str, Any]]) -> list[dict[str, Any]]:
    matching: list[dict[str, Any]] = [pool for pool in pools if pool["name"] and any(word in model for word in re.findall(r"[a-z]{3,}", pool["name"].lower()))]

    return matching or pools


def measure_part(part: str, *, parts: set[str]) -> int:
    shared: int = max((len(os.path.commonprefix([part, other])) for other in parts - {part}), default=0)

    length: int = max(shared + 1, 3)  # the shortest prefix no other part starts with, still readable

    return length if len(part) - length > 2 else len(part)  # the ellipsis takes a character itself


def shorten(part: str, *, length: int) -> str:
    return part if length >= len(part) else f"{part[:length]}…"


def abbreviate_label(label: str, *, labels: set[str], width: int) -> str:
    # an email shrinks by its name and host, the zone stays; any other label shrinks as a whole
    user, at, domain = label.partition("@")
    host, dot, zone = domain.rpartition(".")

    users: set[str] = {other.partition("@")[0] for other in labels}
    hosts: set[str] = {other.partition("@")[2].rpartition(".")[0] for other in labels}

    minimums: list[int] = [measure_part(user, parts=users), measure_part(host, parts=hosts)]
    lengths: list[int] = [len(user), len(host)]

    name: str = label

    # the part with more to spare shrinks first, never below what tells the accounts apart
    while len(name) > width and lengths != minimums:
        index: int = 0 if lengths[0] - minimums[0] >= lengths[1] - minimums[1] else 1
        lengths[index] -= 1

        name = f"{shorten(user, length=lengths[0])}{at}{shorten(host, length=lengths[1])}{dot}{zone}"

    return name


def format_reset(resets_at: float | None, *, now: float) -> str | None:
    if resets_at is None or resets_at <= now:
        return None

    minutes: int = int(resets_at - now) // 60
    days, hours = divmod(minutes // 60, 24)

    if days:
        return f"↻{days}d{hours}h"

    if hours:
        return f"↻{hours}h{minutes % 60}m"

    return f"↻{minutes}m"


def describe_window(window: dict[str, Any], *, now: float) -> str:
    return f"{window['label']} {round(window['remaining'])}%{format_reset(window['resets_at'], now=now) or ''}"


def format_account(*, account: dict[str, Any], pool: dict[str, Any], labels: set[str] | None, width: int | None, now: float) -> str:
    windows: list[str] = [describe_window(window, now=now) for window in pool["windows"]]
    quota: str = " ".join(filter(None, [account["variant"], *windows, "(stale)" if account["stale"] else None]))

    label: str = account["label"]
    if width is not None and labels is not None:
        label = abbreviate_label(label, labels=labels, width=width - len(quota) - 1)

    return " ".join(filter(None, [label, quota]))


def describe_quota(*, accounts: list[dict[str, Any]], model: str = "", labels: set[str] | None = None, width: int | None = None) -> str:
    now: float = time.time()

    quotas: list[str] = [format_account(account=account, pool=pool, labels=labels, width=width, now=now) for account in accounts for pool in match_pools(model=model, pools=account["pools"])]

    return "\n".join(quotas)


def uncloak_model(model_id: str) -> str:
    return model_id.removeprefix(CLOAK_PREFIX)[::-1] if model_id.startswith(CLOAK_PREFIX) else model_id


def split_provider(model_id: str) -> tuple[str, str]:
    # every account but the claude one carries its provider as the model prefix
    provider, separator, model = model_id.partition("/")

    return (provider, model) if separator else ("claude", model_id)


def label_model(*, provider: str, display_name: str) -> str:
    return display_name if provider == "claude" else f"{provider.capitalize()} · {display_name}"
