import fcntl
import hashlib
import json
import os
import subprocess
import sys
import time
from collections.abc import Iterable
from pathlib import Path
from typing import Any
from urllib.parse import quote

from atomic_file import write_file

HOTFIX_FILES: int = 3  # uncommitted files a session keeps in a main checkout; a larger change goes into a worktree

EDIT_GRACE: int = 10  # seconds a claim on a still clean file waits for the edit it was made for

STATE_PATH: Path = Path(os.environ["XDG_RUNTIME_DIR"], "claude-code", "checkout-claims")


def run_git(directory: Path, *arguments: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(["git", "-C", str(directory), *arguments], check=False, capture_output=True, text=True)


def locate_checkout(path: Path) -> tuple[Path, bool] | None:
    directory: Path = path
    while not directory.is_dir():
        directory = directory.parent

    # fails outside a work tree: no repository, a bare one, or inside `.git`
    result: subprocess.CompletedProcess[str] = run_git(directory, "rev-parse", "--path-format=absolute", "--show-toplevel", "--git-dir", "--git-common-dir")
    if result.returncode != 0:
        return None

    toplevel, git_dir, common_dir = result.stdout.splitlines()
    if git_dir == common_dir:
        return Path(toplevel), False

    # a linked worktree has a git dir of its own; the list starts with the main checkout
    worktrees: str = run_git(directory, "worktree", "list", "--porcelain").stdout

    return Path(worktrees.splitlines()[0].removeprefix("worktree ")), True


# the index and work tree status of each file, as in `git status --short`
def list_dirty_files(checkout: Path) -> dict[str, str]:
    status: str = run_git(checkout, "status", "--porcelain=v1", "-z", "--untracked-files=all", "--no-renames").stdout

    return {entry[3:]: entry[:2] for entry in status.split("\0") if entry}


def hash_file(path: Path) -> str | None:
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else None


def locate_claims(checkout: Path) -> Path:
    return STATE_PATH / f"{quote(str(checkout), safe='')}.json"


def load_claims(checkout: Path, *, dirty_files: Iterable[str]) -> dict[str, dict[str, Any]]:
    path: Path = locate_claims(checkout)
    claims: dict[str, dict[str, Any]] = json.loads(path.read_text()) if path.exists() else {}

    now: float = time.time()

    # committed and reverted files are free again; a claim whose file turned dirty no longer waits for its edit, so a commit right after the edit frees it too
    return {file: claim | {"edit_at": None} if file in dirty_files else claim for file, claim in claims.items() if file in dirty_files or (claim["edit_at"] is not None and claim["edit_at"] > now - EDIT_GRACE)}


def save_claims(checkout: Path, *, claims: dict[str, dict[str, Any]]) -> None:
    write_file(locate_claims(checkout), text=json.dumps(claims))


def find_owner(claims: dict[str, dict[str, Any]], *, file: str) -> str | None:
    return claims[file]["session_id"] if file in claims else None


def describe_owner(owner: str | None) -> str:
    return f"claude session `{owner}`" if owner else "an edit outside claude's tools (by hand or in an editor)"


def list_session_files(claims: dict[str, dict[str, Any]], *, session_id: str) -> list[str]:
    return sorted(file for file, claim in claims.items() if claim["session_id"] == session_id)


def describe_move(checkout: Path, *, files: list[str]) -> str:
    return f"This session already has {len(files)} uncommitted files in the main checkout `{checkout}`: {', '.join(f'`{file}`' for file in files)}. A change this size goes into a worktree: call EnterWorktree (it branches from the checkout's HEAD), copy these files there, restore them in the main checkout (`git restore --source=HEAD --staged --worktree -- <file>` for tracked ones, delete new ones), and go on in the worktree."


def guard_edit(hook: dict[str, Any]) -> None:
    path: Path = Path(hook["tool_input"]["notebook_path" if hook["tool_name"] == "NotebookEdit" else "file_path"]).resolve()

    location: tuple[Path, bool] | None = locate_checkout(path)
    if location is None:
        return

    checkout: Path
    in_worktree: bool
    checkout, in_worktree = location

    # a linked worktree belongs to one session
    if in_worktree:
        return

    file: str = str(path.relative_to(checkout))

    dirty_files: dict[str, str] = list_dirty_files(checkout)
    claims: dict[str, dict[str, Any]] = load_claims(checkout, dirty_files=dirty_files)
    owner: str | None = find_owner(claims, file=file)

    reason: str | None = None
    if owner not in {None, hook["session_id"]} and file not in dirty_files:
        reason = f"`{file}` in the main checkout `{checkout}` was taken for an edit by claude session `{owner}` a moment ago. Make your change in a worktree: call EnterWorktree (it branches from the checkout's HEAD)."
    elif owner not in {None, hook["session_id"]} or (owner is None and file in dirty_files):
        reason = f"`{file}` has uncommitted changes from {describe_owner(owner)} in the main checkout `{checkout}`. Make your change in a worktree: call EnterWorktree (it branches from the checkout's HEAD, without those changes)."
    elif owner is None and len(session_files := list_session_files(claims, session_id=hook["session_id"])) >= HOTFIX_FILES:
        reason = describe_move(checkout, files=session_files)

    if reason is not None:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": reason}}))

        return

    claims[file] = {"session_id": hook["session_id"], "edit_at": time.time()}
    save_claims(checkout, claims=claims)


def locate_snapshot(tool_use_id: str) -> Path:
    return STATE_PATH / "commands" / f"{tool_use_id}.json"


def snapshot_command(hook: dict[str, Any]) -> None:
    # from a linked worktree too: moving a change there restores files in the main checkout
    location: tuple[Path, bool] | None = locate_checkout(Path(hook["cwd"]))
    if location is None:
        return

    checkout: Path = location[0]

    path: Path = locate_snapshot(hook["tool_use_id"])
    path.parent.mkdir(parents=True, exist_ok=True)
    write_file(path, text=json.dumps({"checkout": str(checkout), "started_at": time.time(), "dirty_files": {file: [status, hash_file(checkout / file)] for file, status in list_dirty_files(checkout).items()}}))


def claim_command_files(hook: dict[str, Any]) -> None:
    path: Path = locate_snapshot(hook["tool_use_id"])
    if not path.exists():
        return

    snapshot: dict[str, Any] = json.loads(path.read_text())
    path.unlink()

    checkout: Path = Path(snapshot["checkout"])
    dirty_files: dict[str, str] = list_dirty_files(checkout)

    # owners as the command found them; committing its own files frees them
    previous_claims: dict[str, dict[str, Any]] = load_claims(checkout, dirty_files=snapshot["dirty_files"])
    claims: dict[str, dict[str, Any]] = load_claims(checkout, dirty_files=dirty_files)

    # uncommitted changes of others that the command rewrote, staged, committed or reverted
    touched_files: dict[str, str | None] = {file: owner for file, (status, digest) in snapshot["dirty_files"].items() if (owner := find_owner(previous_claims, file=file)) != hook["session_id"] and (dirty_files.get(file) != status or hash_file(checkout / file) != digest)}

    # files the command left dirty; an edit claimed before the command started never came or was committed since
    for file in dirty_files.keys() - snapshot["dirty_files"].keys():
        previous_claim: dict[str, Any] | None = previous_claims.get(file)
        if previous_claim is None or (previous_claim["edit_at"] is not None and previous_claim["edit_at"] < snapshot["started_at"]):
            claims[file] = {"session_id": hook["session_id"], "edit_at": None}

    save_claims(checkout, claims=claims)

    notices: list[str] = [f"This command changed `{file}`, which had uncommitted changes from {describe_owner(owner)} in the main checkout `{checkout}`; put their content back unless the change was asked for." for file, owner in sorted(touched_files.items())]

    session_files: list[str] = list_session_files(claims, session_id=hook["session_id"])
    if len(session_files) > HOTFIX_FILES:
        notices.append(describe_move(checkout, files=session_files))

    if notices:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": hook["hook_event_name"], "additionalContext": "\n".join(notices)}}))


def main() -> None:
    hook: dict[str, Any] = json.load(sys.stdin)

    # parallel sessions read and rewrite the same claims
    STATE_PATH.mkdir(parents=True, exist_ok=True)
    with (STATE_PATH / "lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)

        if hook["tool_name"] != "Bash":
            guard_edit(hook)
        elif hook["hook_event_name"] == "PreToolUse":
            snapshot_command(hook)
        else:
            claim_command_files(hook)


if __name__ == "__main__":
    main()
