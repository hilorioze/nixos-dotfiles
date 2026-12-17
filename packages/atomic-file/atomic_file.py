import os
import threading
from pathlib import Path


def write_file(path: Path, *, text: str) -> None:
    # readers and a crash see the old file or the new one, never a partly written one; the temporary name is hidden from the readers' globs
    temporary_path: Path = path.with_name(f".{path.name}.{os.getpid()}-{threading.get_native_id()}.tmp")  # parallel writers each rename a whole file of their own
    with temporary_path.open("w") as file:
        file.write(text)
        file.flush()
        os.fsync(file.fileno())

    temporary_path.rename(path)

    # the fsync of the file does not cover its new name in the folder
    folder: int = os.open(path.parent, os.O_DIRECTORY)
    os.fsync(folder)
    os.close(folder)
