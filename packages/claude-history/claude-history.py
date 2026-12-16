import argparse
import json
import os
import re
import shutil
import signal
import sys
import unicodedata
from datetime import datetime
from pathlib import Path
from typing import Any

from markdown_it import MarkdownIt
from markdown_it.tree import SyntaxTreeNode

# claude code's dark theme
GREY: str = "38;2;153;153;153"
WHITE: str = "38;2;255;255;255"
SUCCESS: str = "38;2;78;186;101"
FAILURE: str = "38;2;255;107;128"
CODE: str = "38;2;177;185;249"
BOLD: str = "1"
ITALIC: str = "3"
STRIKETHROUGH: str = "9"
PROMPT_BACKGROUND: str = "48;2;55;55;55"
REMOVED_BACKGROUND: str = "48;2;61;1;0"
ADDED_BACKGROUND: str = "48;2;2;40;0"

# tools shown under another name, as claude code does
TOOL_TITLES: dict[str, str] = {
    "Edit": "Update",
    "WebFetch": "Fetch",
    "WebSearch": "Web Search",
}

REJECTION: str = "The user doesn't want to proceed with this tool use."
REJECTION_FEEDBACK: str = "To tell you how to proceed, the user said:"

MARKDOWN: MarkdownIt = MarkdownIt("commonmark").enable(["table", "strikethrough"])

# claude code's table limits
TABLE_COLUMN: int = 3  # narrowest column
TABLE_MARGIN: int = 4  # columns kept free at the right
TABLE_CELL_LINES: int = 4  # a taller cell turns the table into a list
TABLE_ROWS: int = 200

CONTROL: re.Pattern[str] = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|[\x00-\x08\x0b-\x1f\x7f]")

type Span = tuple[str, str, str]  # text, sgr parameters, link target
type Line = list[Span]


# terminal control sequences and characters in tool output would move the cursor or recolor the rows around them
def span(text: str, *, style: str = "", link: str = "") -> Span:
    return (CONTROL.sub("", text.expandtabs(8)), style, link)


def combine(*styles: str) -> str:
    return ";".join(style for style in styles if style)


def parse_arguments() -> argparse.Namespace:
    parser: argparse.ArgumentParser = argparse.ArgumentParser(description="Print the whole conversation of a claude session, the part before its compactions included")
    parser.add_argument("session", help="session id or its unique prefix")

    return parser.parse_args()


def locate_transcript(session: str) -> Path:
    projects: Path = Path(os.environ.get("CLAUDE_CONFIG_DIR", Path.home() / ".claude"), "projects")
    transcripts: list[Path] = list(projects.glob(f"*/{session}*.jsonl"))

    if len(transcripts) != 1:
        sys.exit(f"{len(transcripts)} transcripts match `{session}`")

    return transcripts[0]


# marks, joiners and variation selectors take no column of their own
def measure(text: str) -> int:
    return sum(0 if unicodedata.category(character) in {"Mn", "Me", "Cf"} else 2 if unicodedata.east_asian_width(character) in "WF" else 1 for character in text)


def measure_line(line: Line) -> int:
    return sum(measure(text) for text, _, _ in line)


# greedy word wrap that keeps each word's style; a word longer than a row is cut, spaces after a row's last word are dropped
def wrap(line: Line, *, width: int, rest_width: int | None = None) -> list[Line]:
    first_limit: int = max(width, 1)  # a pane narrower than the indent still gets a column per row
    rest_limit: int = max(rest_width or width, 1)
    rows: list[Line] = [[]]
    used: int = 0

    for text, style, link in line:
        for word in re.findall(r"\S+\s*|\s+", text):
            limit: int = first_limit if len(rows) == 1 else rest_limit

            if used and used + measure(word.rstrip()) > limit:
                rows.append([])
                used = 0
                limit = rest_limit
                word = word.lstrip() or word

            while measure(word.rstrip()) > limit:
                cut: int = cut_at(word, limit=limit)
                rows[-1].append(span(word[:cut], style=style, link=link))
                rows.append([])
                limit = rest_limit
                word = word[cut:]

            fitting: str = word if used + measure(word) <= limit else word.rstrip()
            rows[-1].append(span(fitting, style=style, link=link))
            used += measure(fitting)

    return rows


def cut_at(text: str, *, limit: int) -> int:
    used: int = 0

    for index, character in enumerate(text):
        used += measure(character)

        if used > limit:
            return max(index, 1)

    return len(text)


def wrap_text(text: str, *, style: str, width: int) -> list[Line]:
    return [row for line in text.split("\n") for row in wrap([span(line, style=style)], width=width)]


def indent(rows: list[Line], *, first: Line, rest: Line) -> list[Line]:
    return [(first if index == 0 else rest) + row for index, row in enumerate(rows)]


def fill(row: Line, *, style: str, width: int) -> Line:
    return [*row, span(" " * max(width - measure_line(row), 0), style=style)]


def paint(row: Line, *, colored: bool) -> str:
    if not colored:
        return "".join(text for text, _, _ in row).rstrip()

    painted: list[str] = []

    for text, style, link in row:
        # an empty styled span at a row's start paints the whole row: erase in line fills it with the current background
        styled: str = f"\033[{style}m{text or '\033[K'}\033[0m" if style else text
        painted.append(f"\033]8;;{link}\033\\{styled}\033]8;;\033\\" if link else styled)

    return "".join(painted)


def render_markdown(text: str, *, width: int, columns: int) -> list[Line]:
    return render_blocks(SyntaxTreeNode(MARKDOWN.parse(text)).children, width=width, columns=columns)


# `columns` is the terminal width, which claude code lays tables out against whatever their indent
def render_blocks(nodes: list[SyntaxTreeNode], *, width: int, columns: int) -> list[Line]:
    rows: list[Line] = []

    for node in nodes:
        # a nested list follows its item's text directly, other blocks get a blank line between them
        if rows and node.type not in {"bullet_list", "ordered_list"}:
            rows.append([])

        rows.extend(render_block(node, width=width, columns=columns))

    return rows


def render_block(node: SyntaxTreeNode, *, width: int, columns: int) -> list[Line]:
    match node.type:
        case "paragraph":
            return [row for line in render_inline(node.children[0], style="") for row in wrap(line, width=width)]
        case "heading":
            return [row for line in render_inline(node.children[0], style=BOLD) for row in wrap(line, width=width)]
        case "bullet_list" | "ordered_list":
            return render_list(node, width=width, columns=columns)
        case "fence" | "code_block":
            return wrap_text(node.content.rstrip("\n"), style="", width=width)
        case "blockquote":
            return indent(render_blocks(node.children, width=width - 2, columns=columns), first=[span("▎ ", style=GREY)], rest=[span("▎ ", style=GREY)])
        case "table":
            return render_table(node, columns=columns)
        case "hr":
            return [[span("─" * width, style=GREY)]]
        case _:
            return wrap_text(node.content.rstrip("\n"), style="", width=width)


def render_list(node: SyntaxTreeNode, *, width: int, columns: int) -> list[Line]:
    rows: list[Line] = []
    number: int = int(node.attrs.get("start", 1))

    for item in node.children:
        marker: str = f"{number}. " if node.type == "ordered_list" else "- "
        content: list[Line] = render_blocks(item.children, width=width - len(marker), columns=columns)
        rows.extend(indent(content, first=[span(marker)], rest=[span(" " * len(marker))]))
        number += 1

    return rows


# claude code's table layout: columns that don't fit shrink in proportion to how far they can wrap, and a table that still doesn't fit becomes a list of rows
def render_table(node: SyntaxTreeNode, *, columns: int) -> list[Line]:
    cells: list[list[SyntaxTreeNode]] = [row.children for section in node.children for row in section.children]
    header: list[Line] = [render_cell(cell) for cell in cells[0]]
    body: list[list[Line]] = [[render_cell(cell) for cell in row] for row in cells[1 : TABLE_ROWS + 1]]
    hidden: int = len(cells) - 1 - len(body)
    alignments: list[str] = [str(cell.attrs.get("style", "text-align:left")).removeprefix("text-align:") for cell in cells[0]]
    widths: list[int] = column_widths([header, *body], columns=columns)

    grid: list[list[list[Line]]] = [[wrap(cell, width=width) for cell, width in zip(row, widths, strict=True)] for row in [header, *body]]

    if any(len(lines) > TABLE_CELL_LINES for row in grid for lines in row):
        return render_table_rows(header=header, body=body, hidden=hidden, columns=columns)

    def border(*, left: str, middle: str, right: str) -> Line:
        return [span(left + middle.join("─" * (width + 2) for width in widths) + right)]

    rows: list[Line] = [border(left="┌", middle="┬", right="┐")]

    for index, row in enumerate(grid):
        rows.extend(table_row(row, widths=widths, alignments=["center"] * len(widths) if index == 0 else alignments))

        if index < len(grid) - 1:
            rows.append(border(left="├", middle="┼", right="┤"))

    rows.append(border(left="└", middle="┴", right="┘"))

    if max(measure_line(row) for row in rows) > columns - TABLE_MARGIN:
        return render_table_rows(header=header, body=body, hidden=hidden, columns=columns)

    return rows + ([[span(not_shown(hidden))]] if hidden else [])


def column_widths(table: list[list[Line]], *, columns: int) -> list[int]:
    column_count: int = len(table[0])
    available: int = max(columns - (1 + column_count * 3) - TABLE_MARGIN, column_count * TABLE_COLUMN)
    natural: list[int] = [max(max(measure_line(row[column]), TABLE_COLUMN) for row in table) for column in range(column_count)]

    if sum(natural) <= available:
        return natural

    words: list[int] = [max(longest_word(row[column]) for row in table) for column in range(column_count)]

    if sum(words) <= available:
        spare: int = available - sum(words)
        slack: list[int] = [whole - word for whole, word in zip(natural, words, strict=True)]

        return [word + int(part / sum(slack) * spare) for word, part in zip(words, slack, strict=True)]

    # even single words don't fit: cap every column, `wrap` cuts the words at the cap
    cap: int = available - (column_count - 1) * TABLE_COLUMN

    while sum(min(word, cap) for word in words) > available:
        cap -= 1

    return [min(word, cap) for word in words]


def longest_word(cell: Line) -> int:
    return max([TABLE_COLUMN, *(measure(word) for word in "".join(text for text, _, _ in cell).split())])


# a row of wrapped cells, each centred vertically in the row's height
def table_row(row: list[list[Line]], *, widths: list[int], alignments: list[str]) -> list[Line]:
    height: int = max(len(lines) for lines in row)
    rows: list[Line] = []

    for index in range(height):
        line: Line = [span("│")]

        for lines, width, alignment in zip(row, widths, alignments, strict=True):
            offset: int = index - (height - len(lines)) // 2
            content: Line = lines[offset] if 0 <= offset < len(lines) else []
            padding: int = width - measure_line(content)
            before: int = {"left": 0, "right": padding, "center": padding // 2}[alignment]
            line.extend([span(" " * (1 + before)), *content, span(" " * (padding - before + 1) + "│")])

        rows.append(line)

    return rows


# the list form of a table: each row as `header: value` lines, rows split by a rule
def render_table_rows(*, header: list[Line], body: list[list[Line]], hidden: int, columns: int) -> list[Line]:
    width: int = columns - TABLE_MARGIN
    rule: Line = [span("─" * min(width, 40))]
    rows: list[Line] = []

    for cells in body:
        lines: list[Line] = []

        for name, cell in zip(header, cells, strict=True):
            title: str = "".join(text for text, _, _ in name).strip()
            value: Line = [span(re.sub(r"\s+", " ", text), style=style, link=link) for text, style, link in cell]

            if not title and not measure_line(value):
                continue

            first: int = max(width - measure(f"{title}: "), 10) if title else width
            wrapped: list[Line] = wrap(value, width=first, rest_width=width - 2)
            lines.extend(indent(wrapped, first=[span(f"{title}:", style=BOLD), span(" ")] if title else [], rest=[span("  ")]))

        if lines and rows:
            rows.append(rule)

        rows.extend(lines)

    return rows + ([rule, [span(not_shown(hidden))]] if hidden else [])


def not_shown(hidden: int) -> str:
    return f"… {hidden:,} more {'row' if hidden == 1 else 'rows'} not shown"


def render_cell(cell: SyntaxTreeNode) -> Line:
    return [piece for line in render_inline(cell.children[0], style="") for piece in line] if cell.children else []


# inline markup as styled spans, one line per hard or soft break
def render_inline(node: SyntaxTreeNode, *, style: str, link: str = "") -> list[Line]:
    lines: list[Line] = [[]]

    for child in node.children:
        match child.type:
            case "text" | "html_inline":
                lines[-1].append(span(child.content, style=style, link=link))
            case "code_inline":
                lines[-1].append(span(child.content, style=combine(style, CODE), link=link))
            case "softbreak" | "hardbreak":
                lines.append([])
            case "strong" | "em" | "s" | "link":
                nested: list[Line] = render_inline(
                    child,
                    style=combine(style, {"strong": BOLD, "em": ITALIC, "s": STRIKETHROUGH, "link": ""}[child.type]),
                    link=str(child.attrs["href"]) if child.type == "link" else link,
                )
                lines[-1].extend(nested[0])
                lines.extend(nested[1:])
            case _:
                lines[-1].append(span(child.content, style=style, link=link))

    return lines


def format_time(timestamp: str) -> str:
    return f"{datetime.fromisoformat(timestamp).astimezone():%A %-d %b, %-H:%M}"


def format_duration(milliseconds: int) -> str:
    seconds: int = milliseconds // 1000
    parts: list[str] = [f"{value}{unit}" for value, unit in ((seconds // 3600, "h"), (seconds // 60 % 60, "m"), (seconds % 60, "s")) if value]

    return " ".join(parts) or "0s"


def format_size(size: int) -> str:
    return f"{size}B" if size < 1024 else f"{size / 1024:.1f}KB" if size < 1024**2 else f"{size / 1024**2:.1f}MB"


def count(number: int, *, noun: str) -> str:
    return f"{number} {noun}" if number == 1 else f"{number} {noun}s"


def describe_content(content: str | list[dict[str, Any]]) -> str:
    if isinstance(content, str):
        return content

    return "\n".join(block["text"] if block["type"] == "text" else f"[{block['type']}]" for block in content)


def relative_path(path: str, *, cwd: str) -> str:
    return path.removeprefix(cwd.rstrip("/") + "/")


def tool_title(name: str) -> str:
    if name.startswith("mcp__"):
        server, tool = name.removeprefix("mcp__").split("__", 1)

        return f"{server} - {tool} (MCP)"

    return TOOL_TITLES.get(name, name)


def tool_arguments(block: dict[str, Any], *, cwd: str) -> str:
    arguments: dict[str, Any] = block["input"]

    match block["name"]:
        case "Bash":
            return arguments["command"]
        case "Read":
            path: str = relative_path(arguments["file_path"], cwd=cwd)
            offset: int | None = arguments.get("offset")

            return f"{path} · lines {offset}-{offset + arguments['limit'] - 1}" if offset and arguments.get("limit") else path
        case "Edit" | "Write":
            return relative_path(arguments["file_path"], cwd=cwd)
        case "WebSearch":
            return f'"{arguments["query"]}"'
        case _:
            return ", ".join(f"{key}: {json.dumps(value, ensure_ascii=False)}" for key, value in arguments.items())


# each block of a result is drawn after its own `⎿`
def tool_output(block: dict[str, Any], *, result: dict[str, Any], details: Any, cwd: str, width: int) -> list[list[Line]]:
    content: str = describe_content(result["content"])

    if result.get("is_error") and content.startswith(REJECTION):
        return [[[span("User rejected tool use", style=FAILURE)]]]

    if result.get("is_error"):
        error: list[str] = (details if isinstance(details, str) else content).split("\n")

        # a failed command's output stays plain under its red exit code
        if error[0].startswith("Error: Exit code"):
            return [[[span(error[0], style=FAILURE)], *([span(line)] for line in error[1:])]]

        return [[[span(line, style=FAILURE)] for line in error]]

    match block["name"]:
        case "Bash":
            return bash_output(details)
        case "Read":
            return [[read_output(details)]]
        case "Edit":
            return [patch_output(details["structuredPatch"], width=width)]
        case "Write" if details["type"] == "create":
            lines: list[str] = details["content"].removesuffix("\n").split("\n")
            digits: int = len(str(len(lines)))

            return [[[span("Wrote "), span(str(len(lines)), style=BOLD), span(f" lines to {relative_path(details['filePath'], cwd=cwd)}")], *([span(f"{number:>{digits + 1}} {line}")] for number, line in enumerate(lines, 1))]]
        case "Write":
            return [patch_output(details["structuredPatch"], width=width)]
        case "WebSearch":
            return [[[span(f"Did {count(details['searchCount'], noun='search')} in {round(details['durationSeconds'])}s")]]]
        case "WebFetch":
            return [[[span("Received "), span(format_size(details["bytes"]), style=BOLD), span(f" ({details['code']} {details['codeText']})")], *([span(line)] for line in details["result"].split("\n"))]]
        case _:
            return [[[span(line)] for line in content.split("\n")]]


def read_output(details: dict[str, Any]) -> Line:
    file: dict[str, Any] = details["file"]

    match details["type"]:
        case "image":
            return [span(f"Read image ({format_size(file['originalSize'])})")]
        case "pdf":
            return [span(f"Read PDF ({format_size(file['originalSize'])})")]
        case "parts":
            return [span("Read "), span(str(file["count"]), style=BOLD), span(f" {'page' if file['count'] == 1 else 'pages'} ({format_size(file['originalSize'])})")]
        case "notebook":
            return [span("Read "), span(str(len(file["cells"])), style=BOLD), span(" cells")]
        case _:
            return [span("Read "), span(str(file["numLines"]), style=BOLD), span(" line" if file["numLines"] == 1 else " lines")]


def bash_output(details: dict[str, Any]) -> list[list[Line]]:
    if details.get("backgroundTaskId"):
        return [[[span("Running in the background", style=GREY)]]]

    blocks: list[list[Line]] = [[[span(line)] for line in stream.rstrip("\n").split("\n")] for stream in (details["stdout"], details["stderr"]) if stream.strip()]

    # an output too large for the context keeps a cut copy here and the whole of it in a file
    if details.get("persistedOutputPath"):
        path: str = details["persistedOutputPath"].replace(str(Path.home()), "~", 1)
        blocks.append([[span(f"… more output ({format_size(details['persistedOutputSize'])} in all) saved to {path}")]])

    return blocks or [[[span(details.get("returnCodeInterpretation") or "(No output)")]]]


# diff lines are cut at the row end and continue under their marker, as claude code draws them
def patch_output(hunks: list[dict[str, Any]], *, width: int) -> list[Line]:
    added: int = sum(line.startswith("+") for hunk in hunks for line in hunk["lines"])
    removed: int = sum(line.startswith("-") for hunk in hunks for line in hunk["lines"])
    summary: str = ", ".join(part for part in (added and f"added {count(added, noun='line')}", removed and f"removed {count(removed, noun='line')}") if part) or "no changes"
    digits: int = len(str(max((max(hunk["oldStart"] + hunk["oldLines"], hunk["newStart"] + hunk["newLines"]) for hunk in hunks), default=0)))

    rows: list[Line] = [[span(summary[0].upper() + summary[1:])]]

    for index, hunk in enumerate(hunks):
        if index:
            rows.append([span(" " * digits + "...", style=GREY)])

        old: int = hunk["oldStart"]
        new: int = hunk["newStart"]

        for line in hunk["lines"]:
            marker: str = line[:1]
            number: int = old if marker == "-" else new
            background: str = {"-": REMOVED_BACKGROUND, "+": ADDED_BACKGROUND}.get(marker, "")
            gutter: str = f"{number:>{digits + 1}} {marker or ' '}"
            text: str = line[1:]
            limit: int = width - 12 - len(gutter)

            while True:
                cut: int = cut_at(text, limit=limit)
                rows.append(fill([span(gutter + text[:cut], style=background)], style=background, width=width - 12) if background else [span(gutter + text[:cut])])
                text = text[cut:]

                if not text:
                    break

                gutter = " " * (digits + 2) + (marker or " ")

            old += marker != "+"
            new += marker != "-"

    return rows


def describe_tool(block: dict[str, Any], *, results: dict[str, tuple[dict[str, Any], Any]], cwd: str, width: int) -> list[Line]:
    result: dict[str, Any] | None
    details: Any
    result, details = results.get(block["id"], (None, None))

    if block["name"] == "AskUserQuestion" and isinstance(details, dict):
        header: list[Line] = [[span("●", style=GREY), span(" Answered Claude's questions:", style=GREY)]]
        answers: list[Line] = [[span(line, style=GREY)] for line in describe_answers(details).split("\n")]

        return header + output_rows([answers], width=width)

    failed: bool = bool(result and result.get("is_error"))
    title: str = tool_title(block["name"])
    arguments: list[str] = f"({tool_arguments(block, cwd=cwd)})".split("\n")
    header_rows: list[Line] = wrap([span(title, style=BOLD), span(arguments[0])], width=width - 2, rest_width=width - 2 - len(title))

    # each line of a multi-line argument (a script, a heredoc) wraps on its own under the first
    for argument in arguments[1:]:
        header_rows.extend(wrap([span(argument)], width=width - 2 - len(title)))

    rows: list[Line] = indent(header_rows, first=[span("●", style=FAILURE if failed else SUCCESS), span(" ")], rest=[span(" " * (2 + len(title)))])

    if result is None:
        return rows

    return rows + output_rows(tool_output(block, result=result, details=details, cwd=cwd, width=width), width=width)


def output_rows(blocks: list[list[Line]], *, width: int) -> list[Line]:
    rows: list[Line] = []

    for lines in blocks:
        wrapped: list[Line] = [row for line in lines for row in wrap(line, width=width - 5)]
        rows.extend(indent(wrapped, first=[span("  "), span("⎿", style=GREY), span("  ")], rest=[span("     ")]))

    return rows


def describe_prompt(text: str, *, width: int) -> list[Line]:
    style: str = combine(WHITE, PROMPT_BACKGROUND)
    rows: list[Line] = indent(wrap_text(text, style=style, width=width - 2), first=[span("❯ ", style=combine(GREY, PROMPT_BACKGROUND))], rest=[span("  ", style=PROMPT_BACKGROUND)])

    return [[span("", style=PROMPT_BACKGROUND), *row] for row in rows]


def describe_answers(result: dict[str, Any]) -> str:
    lines: list[str] = []

    for question, answer in result["answers"].items():
        notes: str | None = result.get("annotations", {}).get(question, {}).get("notes")
        lines.append(f"· {question} → {answer}" + (f" ({notes})" if notes else ""))

    return "\n".join(lines)


# a rejected tool call carries the user's words, if any, after a fixed preamble
def describe_rejection(text: str) -> str | None:
    if text.startswith(REJECTION) and REJECTION_FEEDBACK in text:
        return text.split(REJECTION_FEEDBACK, 1)[1].strip()

    return None


# slash commands are stored as tags around the command, followed by entries with its output
def describe_command(content: str, *, width: int) -> list[list[Line]]:
    if content.startswith("<command-name>"):
        name: str = content.split("<command-name>")[1].split("</command-name>")[0]
        arguments: str = content.split("<command-args>")[1].split("</command-args>")[0] if "<command-args>" in content else ""

        return [describe_prompt(f"{name} {arguments}".strip(), width=width)]

    if content.startswith("<local-command-stdout>"):
        output: str = content.removeprefix("<local-command-stdout>").removesuffix("</local-command-stdout>").strip()

        return [output_rows([[[span(line, style=GREY)] for line in output.split("\n")]], width=width)] if output else []

    if content.startswith("<local-command-caveat>"):
        return []

    return [describe_prompt(content, width=width)]


def describe_user(entry: dict[str, Any], *, width: int) -> list[list[Line]]:
    if entry.get("isMeta") or entry.get("isCompactSummary") or entry.get("origin", {"kind": "human"})["kind"] != "human":
        return []

    content: str | list[dict[str, Any]] = entry["message"]["content"]

    if isinstance(content, str):
        return describe_command(content, width=width)

    results: list[dict[str, Any]] = [block for block in content if block["type"] == "tool_result"]

    if results:
        feedback: str | None = describe_rejection(describe_content(results[0]["content"])) if results[0].get("is_error") else None

        return [describe_prompt(feedback, width=width)] if feedback else []

    images: int = 0
    parts: list[str] = []

    for block in content:
        if block["type"] == "image":
            images += 1
            parts.append(f"[Image #{images}]")
        elif block["type"] == "text":
            parts.append(block["text"])

    return [describe_prompt("\n".join(parts), width=width)]


def describe_assistant(entry: dict[str, Any], *, results: dict[str, tuple[dict[str, Any], Any]], width: int) -> list[list[Line]]:
    items: list[list[Line]] = []

    for block in entry["message"]["content"]:
        if block["type"] == "text" and block["text"].strip():
            items.append(indent(render_markdown(block["text"], width=width - 2, columns=width), first=[span("●", style=WHITE), span(" ")], rest=[span("  ")]))
        elif block["type"] == "tool_use" and block["name"] != "ToolSearch":
            items.append(describe_tool(block, results=results, cwd=entry["cwd"], width=width))

    return items


def describe_entry(entry: dict[str, Any], *, results: dict[str, tuple[dict[str, Any], Any]], width: int) -> list[list[Line]]:
    if entry.get("isSidechain"):
        return []

    match entry["type"], entry.get("subtype") or entry.get("attachment", {}).get("type"):
        case "system", "compact_boundary":
            return [[[span(f"✻ Conversation compacted · {format_time(entry['timestamp'])}", style=GREY)]]]
        case "system", "turn_duration":
            return [[[span(f"✻ Worked for {format_duration(entry['durationMs'])} · done {format_time(entry['timestamp'])}", style=GREY)]]]
        case "attachment", "queued_command" if entry["attachment"]["commandMode"] == "prompt":
            return [describe_prompt(describe_content(entry["attachment"]["prompt"]), width=width)]
        case "attachment", "queued_command" if entry["attachment"]["commandMode"] == "task-notification":
            # older notifications carry no `<status>`, every one says how the task ended in its summary
            summary: str = entry["attachment"]["prompt"].split("<summary>")[1].split("</summary>")[0]

            return [indent(wrap_text(summary, style="", width=width - 2), first=[span("●", style=SUCCESS if " completed " in summary else FAILURE), span(" ")], rest=[span("  ")])]
        case "user", _:
            return describe_user(entry, width=width)
        case "assistant", _:
            return describe_assistant(entry, results=results, width=width)
        case _:
            return []


# tool results arrive in later entries; index them by the call they answer
def collect_results(entries: list[dict[str, Any]]) -> dict[str, tuple[dict[str, Any], Any]]:
    results: dict[str, tuple[dict[str, Any], Any]] = {}

    for entry in entries:
        if entry["type"] == "user" and isinstance(entry["message"]["content"], list):
            for block in entry["message"]["content"]:
                if block["type"] == "tool_result":
                    results[block["tool_use_id"]] = (block, entry.get("toolUseResult"))

    return results


def main() -> None:
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)  # exit quietly when `less` or `head` closes the pipe

    arguments: argparse.Namespace = parse_arguments()
    colored: bool = sys.stdout.isatty()
    width: int = shutil.get_terminal_size().columns

    with locate_transcript(arguments.session).open(encoding="utf-8") as transcript:
        entries: list[dict[str, Any]] = [json.loads(line) for line in transcript]

    results: dict[str, tuple[dict[str, Any], Any]] = collect_results(entries)
    first: bool = True

    for entry in entries:
        for item in describe_entry(entry, results=results, width=width):
            if not first:
                print()

            print("\n".join(paint(row, colored=colored) for row in item))
            first = False


if __name__ == "__main__":
    main()
