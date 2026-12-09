import argparse
import json
import subprocess
from pathlib import Path
from time import monotonic
from typing import Any

from tailnet_wake import fetch_peers, wake_remotely

PEERS_LIFETIME_SECONDS: int = 60


def parse_arguments() -> argparse.Namespace:
    parser: argparse.ArgumentParser = argparse.ArgumentParser()

    parser.add_argument("--nflog-group", type=int, required=True)
    parser.add_argument("--node", type=Path, required=True)
    parser.add_argument("--neighbours", type=Path, required=True)

    return parser.parse_args()


def main() -> None:
    arguments: argparse.Namespace = parse_arguments()

    # the host's node as the host published it last, with the public address of the network it sleeps in
    node: dict[str, Any] = json.loads(arguments.node.read_text())

    # the hosts that were behind its router then, by their node names
    neighbours: list[str] = json.loads(arguments.neighbours.read_text())

    capture_command: list[str] = ["tcpdump", f"--interface=nflog:{arguments.nflog_group}", "--immediate-mode", "-l", "-n"]

    peers: list[dict[str, Any]] = []
    fetched_at: float = float("-inf")
    with subprocess.Popen(capture_command, stdout=subprocess.PIPE, text=True) as capture:
        assert capture.stdout is not None  # `stdout=PIPE` always opens it

        for _ in capture.stdout:
            # every packet of a waking connection is a trigger, and fetching the peers takes a call per peer
            if monotonic() - fetched_at > PEERS_LIFETIME_SECONDS:
                peers = fetch_peers()
                fetched_at = monotonic()

            # the substitute is the host's node, so the peers of its network accept its magic packets
            wake_remotely(node, peers=peers, neighbours=neighbours)


if __name__ == "__main__":
    main()
