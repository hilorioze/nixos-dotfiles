import hashlib
import json
import os
import sys
import time
import urllib.request
from pathlib import Path
from typing import Any

from atomic_file import write_file
from claude_code_rate_limits import save_rate_limits
from claude_code_status import compose_status_line, get
from cliproxyapi_format import format_claude_plan

PROFILE_URL: str = "https://api.anthropic.com/api/oauth/profile"


# the token claude signs its requests with
def read_access_token() -> str:
    # claude keeps `CLAUDE_CODE_OAUTH_TOKEN` from the processes it starts; only its own environment has it
    for variable in Path(f"/proc/{os.getppid()}/environ").read_bytes().split(b"\0"):
        if variable.startswith(b"CLAUDE_CODE_OAUTH_TOKEN="):
            return variable.partition(b"=")[2].decode()

    credentials_path: Path = Path(os.environ.get("CLAUDE_CONFIG_DIR", "~/.claude"), ".credentials.json").expanduser()

    return json.loads(credentials_path.read_text())["claudeAiOauth"]["accessToken"]


def read_profile(token: str) -> dict[str, Any]:
    path: Path = Path(os.environ["XDG_RUNTIME_DIR"], "claude-code", "profiles", f"{hashlib.sha256(token.encode()).hexdigest()}.json")
    if path.exists():
        return json.loads(path.read_text())

    request: urllib.request.Request = urllib.request.Request(PROFILE_URL, headers={"Authorization": f"Bearer {token}", "anthropic-beta": "oauth-2025-04-20"})

    # only claude trusts the certificate of the remote control proxy
    opener: urllib.request.OpenerDirector = urllib.request.build_opener(urllib.request.ProxyHandler({}))

    with opener.open(request, timeout=5) as response:
        profile: dict[str, Any] = json.load(response)

    path.parent.mkdir(parents=True, exist_ok=True)
    write_file(path, text=json.dumps(profile))

    return profile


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

    profile: dict[str, Any] = read_profile(read_access_token())

    return [{"label": profile["account"]["email"], "variant": format_claude_plan(profile["organization"]["organization_type"]), "pools": [{"name": None, "windows": windows}], "stale": False}]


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
