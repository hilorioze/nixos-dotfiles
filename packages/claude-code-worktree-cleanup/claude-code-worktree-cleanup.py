import contextlib
import os
import subprocess
import sys
from pathlib import Path

# ignored files the repositories' own tooling regenerates (devenv, direnv, nix builds, linters); anything else ignored may exist nowhere else
REGENERATED_NAMES: set[str] = {
    ".devenv",
    ".direnv",
    ".mypy_cache",
    ".pre-commit-config.yaml",
    ".ruff_cache",
    "__pycache__",
}

# devenv's own bookkeeping in `.devenv/state`; its services (postgres, nats, garage) keep their data next to it
DEVENV_REGENERATED_STATE: set[str] = {
    "files.json",
    "git-hooks-install",
    "npm-install.lock",
    "prek",
    "tasks.db",
    "tasks.db-shm",
    "tasks.db-wal",
    "tasks.db.init.lock",
    "venv",
}


def run_git(directory: Path, *arguments: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(["git", "-C", str(directory), *arguments], check=False, capture_output=True, text=True)


def is_in_use(worktree: Path) -> bool:
    for process in Path("/proc").iterdir():
        # processes exit while the list is read
        with contextlib.suppress(OSError):
            if process.name.isdigit() and process.stat().st_uid == os.getuid():
                directory: Path = Path(os.readlink(process / "cwd"))
                if directory == worktree or worktree in directory.parents:
                    return True

    return False


def is_disposable(worktree: Path) -> bool:
    status: subprocess.CompletedProcess[str] = run_git(worktree, "status", "--porcelain=v1", "-z", "--ignored", "--untracked-files=normal")
    if status.returncode:
        return False

    for entry in filter(None, status.stdout.split("\0")):
        path: Path = worktree / entry[3:]

        # `nix build` leaves `result*` symlinks; a real file or directory with such a name is someone's data
        if not entry.startswith("!! ") or (path.name not in REGENERATED_NAMES and not (path.name.startswith("result") and path.is_symlink())):
            return False

        if path.name == ".devenv" and (path / "state").is_dir() and not {state.name for state in (path / "state").iterdir()} <= DEVENV_REGENERATED_STATE:
            return False

    return True


def is_landed(*, checkout: Path, head: str) -> bool:
    target: str = run_git(checkout, "symbolic-ref", "--quiet", "HEAD").stdout.strip()
    if not target:
        return False

    # merging the tip into the checkout's branch leaves its tree unchanged when the branch holds the tip's changes; a clean merge that changes it would bring them back
    merged: subprocess.CompletedProcess[str] = run_git(checkout, "merge-tree", "--write-tree", "--no-messages", target, head)
    if merged.returncode == 0:
        return merged.stdout.strip() == run_git(checkout, "rev-parse", f"{target}^{{tree}}").stdout.strip()

    # only conflicts get here: a tip that reached the checkout's branch stays in its reflog; it is rewritten there since (amend, autosquash, signing, a reset onto rebuilt commits), not dropped, when every move that took it off the branch went to a commit holding the changes it left
    entries: list[str] = run_git(checkout, "reflog", "show", "--format=%H", target).stdout.split()  # newest first
    holds: list[bool] = [run_git(checkout, "merge-base", "--is-ancestor", head, entry).returncode == 0 for entry in entries]
    if not any(holds):
        return False

    for index in range(1, len(entries)):
        if holds[index] and not holds[index - 1] and not is_kept(checkout=checkout, left=entries[index], moved_to=entries[index - 1]):
            return False

    return True


# merging the left tip into the new one changes nothing when the move kept its changes; a reset that dropped them would bring them back
def is_kept(*, checkout: Path, left: str, moved_to: str) -> bool:
    merged: subprocess.CompletedProcess[str] = run_git(checkout, "merge-tree", "--write-tree", "--no-messages", moved_to, left)

    return merged.returncode == 0 and merged.stdout.strip() == run_git(checkout, "rev-parse", f"{moved_to}^{{tree}}").stdout.strip()


def main() -> None:
    # claude creates worktrees in `<repository>/.claude/worktrees/<name>`
    for worktree in Path(sys.argv[1]).glob("*/.claude/worktrees/*"):
        checkout: Path = worktree.parents[2]
        branch: str = run_git(worktree, "branch", "--show-current").stdout.strip()
        if not branch or not is_disposable(worktree):
            continue

        # a branch tracking a remote one (a pull request) lives on after it lands
        if run_git(worktree, "rev-parse", "--verify", "--quiet", f"{branch}@{{upstream}}").returncode == 0:
            continue

        head: str = run_git(worktree, "rev-parse", "--verify", "HEAD").stdout.strip()
        if not is_landed(checkout=checkout, head=head) or is_in_use(worktree):
            continue

        removed: subprocess.CompletedProcess[str] = run_git(checkout, "worktree", "remove", str(worktree))
        if removed.returncode:
            print(removed.stderr.strip(), file=sys.stderr)

            continue

        # leave the branch alone if another checkout has it open
        ref: str = f"refs/heads/{branch}"
        if run_git(checkout, "for-each-ref", "--format=%(objectname) %(worktreepath)", ref).stdout.strip() != head:
            continue

        # `branch --delete` rejects rewritten history; delete only the tip we checked
        deleted: subprocess.CompletedProcess[str] = run_git(checkout, "update-ref", "--no-deref", "-d", ref, head)
        if deleted.returncode:
            print(deleted.stderr.strip(), file=sys.stderr)

            continue

        # unlike `git branch`, `update-ref` leaves branch settings such as vscode's `vscode-merge-base` behind
        run_git(checkout, "config", "remove-section", "--local", f"branch.{branch}")

        print(f"removed {worktree} ({branch})")


if __name__ == "__main__":
    main()
