import json
import os
from pathlib import Path
from typing import Any

from atomic_file import write_file


def locate_rate_limits(session_id: str) -> Path:
    return Path(os.environ["XDG_RUNTIME_DIR"], "claude-code", "rate-limits", f"{session_id}.json")


# claude passes the plan limits only to the status line command
def save_rate_limits(session_id: str, *, rate_limits: dict[str, Any]) -> None:
    path: Path = locate_rate_limits(session_id)
    path.parent.mkdir(parents=True, exist_ok=True)

    write_file(path, text=json.dumps(rate_limits))


def load_rate_limits(session_id: str) -> dict[str, Any] | None:
    path: Path = locate_rate_limits(session_id)
    if not path.exists():
        return None

    return json.loads(path.read_text())
