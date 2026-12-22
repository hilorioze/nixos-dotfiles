import json
import os
import sys
from datetime import timedelta
from pathlib import Path


def find_newest_snapshot_time(repository_path: Path) -> float:
    # 0 before the first backup, so a host that never made one alerts too
    return max((path.stat().st_mtime for path in (repository_path / "snapshots").glob("*")), default=0)


def main() -> None:
    repositories_path: Path = Path(sys.argv[1])
    max_snapshot_ages: dict[str, int] = json.loads(Path(sys.argv[2]).read_text())

    lines: list[str] = []
    for host_name, days in max_snapshot_ages.items():
        labels: str = f'{{repository="{host_name}"}}'

        lines.append(f"restic_newest_snapshot_timestamp_seconds{labels} {find_newest_snapshot_time(repositories_path / host_name)}")
        lines.append(f"restic_max_snapshot_age_seconds{labels} {timedelta(days=days).total_seconds()}")

    metrics_path: Path = Path(os.environ["RUNTIME_DIRECTORY"]) / "restic.prom"
    temporary_path: Path = metrics_path.with_suffix(".tmp")

    temporary_path.write_text("\n".join(lines) + "\n")
    temporary_path.rename(metrics_path)


if __name__ == "__main__":
    main()
