import fcntl
import json
import os
import sys
import time
from datetime import datetime
from pathlib import Path
from typing import Any

from atomic_file import write_file
from claude_code_rate_limits import load_rate_limits

# used share of a window that leaves enough for a wrap-up and a compaction; a percent of the week is several percents of a 5h window
THRESHOLDS: dict[str, float] = {
    "five_hour": 95,
    "seven_day": 98,
}

NAMES: dict[str, str] = {
    "five_hour": "5h quota",
    "seven_day": "7d quota",
}

CACHE_TTL: int = 3600  # claude caches the prompt for 1h after the last request


def locate_wrap_ups(session_id: str) -> Path:
    return Path(os.environ["XDG_RUNTIME_DIR"], "claude-code", "quota-wrap-ups", f"{session_id}.json")


def describe_wrap_up(window: str, *, limit: dict[str, Any], now: float) -> str:
    resets_at: str = f"{datetime.fromtimestamp(limit['resets_at']):%a %H:%M}"

    if limit["resets_at"] > now + CACHE_TTL:
        compaction: str = "It resets after the prompt cache expires: end the turn with a /compact for the next run, unless the user announced a banked usage reset."
    else:
        compaction = "It resets before the prompt cache expires: no /compact, unless the user said they'll be away past the cache's expiry."

    return f"[{NAMES[window]} {limit['used_percentage']:.0f}% used, resets {resets_at}. Wrap up: finish the piece in hand and at most two more like it, then stop and tell the user the quota is nearly used up, what's done and what's left. {compaction}]"


def main() -> None:
    hook: dict[str, Any] = json.load(sys.stdin)

    # a gateway session spends the quotas of cliproxyapi's accounts; limits saved under its id come from a native run of the same session
    if os.environ.get("CLAUDE_CODE_GATEWAY"):
        return

    # the status line saves them, once it has run in this session
    rate_limits: dict[str, Any] | None = load_rate_limits(hook["session_id"])
    if rate_limits is None:
        return

    path: Path = locate_wrap_ups(hook["session_id"])
    path.parent.mkdir(parents=True, exist_ok=True)

    # parallel tool calls run this hook at once; only one of them gives the wrap-up
    with path.with_name(f".{path.name}.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)

        wrap_ups: dict[str, int] = json.loads(path.read_text()) if path.exists() else {}

        now: float = time.time()

        for window, threshold in THRESHOLDS.items():
            limit: dict[str, Any] | None = rate_limits.get(window)
            if limit is None or limit["used_percentage"] < threshold or limit["resets_at"] <= now or wrap_ups.get(window) == limit["resets_at"]:
                continue

            # one wrap-up per window
            wrap_ups[window] = limit["resets_at"]
            write_file(path, text=json.dumps(wrap_ups))

            print(json.dumps({"hookSpecificOutput": {"hookEventName": hook["hook_event_name"], "additionalContext": describe_wrap_up(window, limit=limit, now=now)}}))

            return


if __name__ == "__main__":
    main()
