import re
from typing import Any

from cliproxyapi_format import describe_quota


def get(session: dict[str, Any], *keys: str) -> Any:
    value: Any = session

    for key in keys:
        if not isinstance(value, dict):
            return None

        value = value.get(key)

    return value


def colorize(code: int, text: str) -> str:
    return f"\033[{code}m{text}\033[0m"


def format_directory(directory: str, *, home: str) -> str:
    separator: str = "\\" if "\\" in home else "/"  # claude on windows reports windows paths

    if directory == home or directory.startswith(home + separator):
        return "~" + directory[len(home) :]

    return directory


def measure(line: str) -> int:
    return len(re.sub(r"\033\[[0-9;]*m", "", line))


def wrap(items: list[str], separator: str, width: int) -> list[str]:
    lines: list[list[str]] = [[]]

    for item in items:
        if lines[-1] and measure(separator.join([*lines[-1], item])) > width:
            lines.append([])

        lines[-1].append(item)

    return [separator.join(line) for line in lines]


# claude cuts off what doesn't fit a line, so each line ends with what matters least
def compose_status_line(*, session: dict[str, Any], home: str, model: str, accounts: list[dict[str, Any]], labels: set[str], columns: int) -> str:
    items: list[str] = []

    directory: str | None = get(session, "workspace", "current_dir") or get(session, "cwd")
    if directory:
        items.append(colorize(32, format_directory(directory, home=home)))

    title: list[str | None] = [get(session, "model", "display_name"), get(session, "effort", "level")]
    if any(title):
        items.append(colorize(36, " ".join(filter(None, title))))

    tail: list[str] = []

    context: float | None = get(session, "context_window", "used_percentage")
    if context is not None:
        tail.append(colorize(32, f"Context {round(context)}% used"))

    session_id: str | None = get(session, "session_id")
    if session_id:
        tail.append(colorize(36, session_id))

    separator: str = colorize(2, " · ")

    width: int = columns - 4  # the footer pads both sides by two columns

    # the quota takes what is left of the line, then of the line without the tail, then a line of its own
    budgets: list[int] = [
        width - measure(separator.join(items + tail)) - measure(separator),
        width - measure(separator.join(items)) - measure(separator),
        width,
    ]

    quota: str = ""

    for budget in budgets:
        quota = describe_quota(model=model, accounts=accounts, labels=labels, width=budget)

        # several accounts take a line each
        if "\n" in quota:
            quotas: list[str] = describe_quota(model=model, accounts=accounts, labels=labels, width=width).splitlines()

            return "\n".join(wrap(items + tail, separator, width) + [colorize(35, line) for line in quotas])

        if measure(quota) <= budget:
            break

    if quota:
        items.append(colorize(35, quota))

    return "\n".join(wrap(items + tail, separator, width))
