import argparse
import datetime
import os
import queue
import signal
import socket
import subprocess
import threading
import time
from pathlib import Path
from typing import IO, cast

TRACKED_DIRECTORIES: list[str] = ["memory", "memory-cvp", "tools"]

IGNORED_PATTERNS: list[str] = [
    ".stfolder",
    ".syncthing.*",
    "__pycache__",
]

EXCHANGE_QUIET_SECONDS: int = 10

# an edit may wait for a permission check before it runs
AUTHOR_MAX_AGE_SECONDS: int = 60


def parse_arguments() -> argparse.Namespace:
    argument_parser: argparse.ArgumentParser = argparse.ArgumentParser()
    argument_parser.add_argument("work_tree", type=Path)
    argument_parser.add_argument("exchange_directory", type=Path)
    argument_parser.add_argument("authors_directory", type=Path)

    return argument_parser.parse_args()


def run_git(*arguments: str, check: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(["git", *arguments], check=check, stdout=subprocess.PIPE, text=True)


def initialize_repository(own_directory: Path) -> None:
    run_git("init", "--quiet", "--initial-branch=main")

    repository: Path = Path(os.environ["GIT_DIR"])

    # left behind by a power loss; git refuses to commit and export while they exist
    for lock_path in [*repository.rglob("*.lock"), *own_directory.glob("*.lock")]:
        lock_path.unlink()

    (repository / "info/exclude").write_text("\n".join(IGNORED_PATTERNS) + "\n")

    # continue the exported history after a reinstall; a new one would overwrite it on every host
    if run_git("rev-parse", "--quiet", "--verify", "main", check=False).returncode:
        for path in sorted(own_directory.glob("*.bundle")):
            run_git("fetch", "--quiet", "--update-head-ok", str(path), "main:main")


# claude's hook names the model and session of an edit in a file called after the edited path, or its top directory
def find_author(path: str, *, authors_directory: Path) -> tuple[str, str] | None:
    for name in (path.replace("/", "%"), path.split("/")[0]):
        author_path: Path = authors_directory / name
        if author_path.exists() and time.time() - author_path.stat().st_mtime < AUTHOR_MAX_AGE_SECONDS:
            model, session = author_path.read_text().splitlines()

            return model, session

    return None


def commit_changes(authors_directory: Path) -> None:
    # fails when a file changes while it is read; that change brings its own event
    run_git("add", "--all", "--", *TRACKED_DIRECTORIES, check=False)

    paths_by_author: dict[tuple[str, str] | None, list[str]] = {}
    for path in run_git("diff", "--cached", "--name-only", "--no-renames", "-z").stdout.split("\0")[:-1]:
        paths_by_author.setdefault(find_author(path, authors_directory=authors_directory), []).append(path)

    for author, paths in paths_by_author.items():
        message: list[str] = [f"--message={' '.join(paths[:3])}"]
        environment: dict[str, str] = dict(os.environ)
        if author:
            model, session = author
            message.append(f"--message={session}")
            environment["GIT_AUTHOR_NAME"] = model

        # fails when a file changes again meanwhile; that change brings its own event
        subprocess.run(["git", "commit", "--quiet", *message, "--only", "--", *paths], check=False, env=environment)


def export_history(own_directory: Path) -> None:
    month: str = f"{datetime.datetime.now():%Y-%m}"

    # a file per month keeps the exports small; each one continues from the tip of the one before
    previous_bundles: list[Path] = sorted(path for path in own_directory.glob("*.bundle") if path.stem < month)
    exported: list[str] = [f"^{run_git('bundle', 'list-heads', str(previous_bundles[-1])).stdout.split()[0]}"] if previous_bundles else []

    # git refuses to create an empty bundle
    if run_git("rev-list", "--max-count=1", "main", *exported).stdout:
        run_git("bundle", "create", "--quiet", str(own_directory / f"{month}.bundle"), "main", *exported)


def import_histories(*, exchange_directory: Path, own_directory: Path) -> None:
    # a bundle that arrives before the one it continues is refused, and read again with the next change
    for path in sorted(exchange_directory.glob("*/*.bundle")):
        if path.parent != own_directory:
            run_git("fetch", "--quiet", str(path), f"+main:refs/remotes/{path.parent.name}/main", check=False)


def queue_changes(*, watcher_output: IO[str], changed_paths: queue.Queue[Path | None]) -> None:
    for line in watcher_output:
        changed_paths.put(Path(line.rstrip("\n")))


def main() -> None:
    arguments: argparse.Namespace = parse_arguments()

    own_directory: Path = arguments.exchange_directory / socket.gethostname()
    own_directory.mkdir(parents=True, exist_ok=True)

    initialize_repository(own_directory)

    watched_directories: list[str] = [str(arguments.work_tree / name) for name in TRACKED_DIRECTORIES]
    watcher: subprocess.Popen[str] = subprocess.Popen(
        [
            "inotifywait",
            "--monitor",
            "--recursive",
            "--event",
            "close_write,create,delete,move",
            "--exclude",
            r"/(__pycache__|\.syncthing\.)",
            "--format",
            "%w%f",
            *watched_directories,
            str(arguments.exchange_directory),
            f"@{own_directory}",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )

    # changes made before the watches are up would go unnoticed
    for line in cast(IO[str], watcher.stderr):
        if "Watches established" in line:
            break

    changed_paths: queue.Queue[Path | None] = queue.Queue()
    threading.Thread(target=queue_changes, kwargs={"watcher_output": watcher.stdout, "changed_paths": changed_paths}, daemon=True).start()

    # let a running git command finish; killed midway, it would leave its lock behind
    signal.signal(signal.SIGTERM, lambda *_: changed_paths.put(None))

    commit_changes(arguments.authors_directory)

    is_exchanged: bool = False
    while watcher.poll() is None:
        try:
            path: Path | None = changed_paths.get(timeout=EXCHANGE_QUIET_SECONDS)
        except queue.Empty:
            if not is_exchanged:
                commit_changes(arguments.authors_directory)  # files written into a new directory before its watch was up
                export_history(own_directory)
                import_histories(exchange_directory=arguments.exchange_directory, own_directory=own_directory)
                is_exchanged = True

            continue

        if path is None:
            break

        is_exchanged = False
        if not path.is_relative_to(arguments.exchange_directory):
            commit_changes(arguments.authors_directory)

    commit_changes(arguments.authors_directory)
    export_history(own_directory)


if __name__ == "__main__":
    main()
