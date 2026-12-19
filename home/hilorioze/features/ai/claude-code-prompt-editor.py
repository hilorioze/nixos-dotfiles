import os
import subprocess
import sys
from pathlib import Path
from time import time_ns

from atomic_file import write_file


def main() -> None:
    drafts: Path = Path(sys.argv[1])
    temporary: Path = Path(sys.argv[2])
    command: list[str] = sys.argv[3:]

    target: str = command[-1].rsplit(":", 1)[0] if "-g" in command else command[-1]
    prompt: Path = Path(target)
    if prompt.parent.parent != temporary or not prompt.match("claude-*/claude-prompt-*.md"):
        os.execv(command[0], command)

    drafts.mkdir(mode=0o700, parents=True, exist_ok=True)
    mask: int = os.umask(0o077)

    # claude unlinks the prompt as soon as the editor returns, even without a save
    original: str = prompt.read_text(newline="")
    version: str = f"{time_ns()}-{prompt.stem}"
    write_file(drafts / f"{version}-before.md", text=original)

    result: subprocess.CompletedProcess = subprocess.run(command, check=False, umask=mask)

    edited: str = prompt.read_text(newline="")
    if edited != original:
        write_file(drafts / f"{version}-after.md", text=edited)

    sys.exit(result.returncode)


if __name__ == "__main__":
    main()
