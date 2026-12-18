import json
import os
import sys
import time
from typing import Any

from claude_code_rate_limits import save_rate_limits
from claude_code_status import compose_status_line, get
from cliproxyapi_format import format_claude_plan


# the limits claude reports itself, as an account of the gateway's quotas
def read_own_accounts(session: dict[str, Any]) -> list[dict[str, Any]]:
    now: float = time.time()

    windows: list[dict[str, Any]] = []

    for window, limit in (("5h", get(session, "rate_limits", "five_hour")), ("7d", get(session, "rate_limits", "seven_day"))):
        if limit is None:
            continue

        # claude refreshes the limits only from its api responses; show a window past its reset as full
        windows.append({"label": window, "remaining": 100 if limit["resets_at"] <= now else 100 - limit["used_percentage"], "resets_at": limit["resets_at"]})

    if not windows:
        return []

    with open(os.path.expanduser("~/.claude.json")) as file:
        account: dict[str, Any] = json.load(file)["oauthAccount"]

    return [{"label": account["emailAddress"], "variant": format_claude_plan(account.get("organizationType")), "pools": [{"name": None, "windows": windows}], "stale": False}]


def main() -> None:
    session: dict[str, Any] = json.load(sys.stdin)

    rate_limits: dict[str, Any] | None = get(session, "rate_limits")
    if rate_limits is not None:
        save_rate_limits(session["session_id"], rate_limits=rate_limits)

    accounts: list[dict[str, Any]] = read_own_accounts(session)

    print(
        compose_status_line(
            session=session,
            home=os.path.expanduser("~"),
            accounts=accounts,
            labels={account["label"] for account in accounts},
            columns=int(os.environ["COLUMNS"]),  # claude passes its terminal's width
        )
    )


if __name__ == "__main__":
    main()
