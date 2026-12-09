import argparse
import re
import subprocess
from ipaddress import ip_address
from pathlib import Path
from threading import Thread
from time import CLOCK_BOOTTIME, clock_gettime
from typing import Any

from tailnet_wake import broadcast, build_magic_packet, fetch_peers, list_endpoint_addresses, list_tailnet_addresses, list_wake_macs, wake_remotely

PEERS_LIFETIME_SECONDS: int = 60


def parse_arguments() -> argparse.Namespace:
    parser: argparse.ArgumentParser = argparse.ArgumentParser()

    parser.add_argument("--nflog-group", type=int, required=True)

    return parser.parse_args()


def parse_destination(packet: str) -> str:
    # `IP 100.64.0.1.49152 > 100.64.0.2.22: Flags [S], ...` or `IP6 fd7a::1 > fd7a::2: ICMP6, echo request, ...`
    return re.findall(r"> ((?:\d+\.){3}\d+|[\da-f:]+[\da-f])", packet)[0]


def list_local_addresses(peer: dict[str, Any]) -> list[str]:
    return [address for address in list_endpoint_addresses(peer) if ip_address(address).is_private]


def list_connected_interfaces() -> list[str]:
    return [path.parent.name for path in Path("/sys/class/net").glob("*/device") if (path.parent / "operstate").read_text().strip() == "up"]


def wake_locally(destination: dict[str, Any]) -> None:
    for mac in list_wake_macs(destination):
        for interface in list_connected_interfaces():
            broadcast(build_magic_packet(mac), interface=interface)


def wake_address(address: str, *, peers: list[dict[str, Any]]) -> None:
    for peer in peers:
        if address in list_tailnet_addresses(peer) + list_local_addresses(peer):
            wake_locally(peer)

        if address in list_tailnet_addresses(peer):  # hosts of other networks can have the same local address
            wake_remotely(peer, peers=peers)


def main() -> None:
    arguments: argparse.Namespace = parse_arguments()

    capture_command: list[str] = ["tcpdump", f"--interface=nflog:{arguments.nflog_group}", "--immediate-mode", "-l", "-n", "-t"]

    peers: list[dict[str, Any]] = []
    fetched_at: float = float("-inf")
    with subprocess.Popen(capture_command, stdout=subprocess.PIPE, text=True) as capture:
        assert capture.stdout is not None  # `stdout=PIPE` always opens it

        for packet in capture.stdout:
            # every packet of a waking connection is a trigger, and fetching the peers takes a call per peer; the boot clock counts the time asleep too
            if clock_gettime(CLOCK_BOOTTIME) - fetched_at > PEERS_LIFETIME_SECONDS:
                peers = fetch_peers()
                fetched_at = clock_gettime(CLOCK_BOOTTIME)

            Thread(target=wake_address, args=[parse_destination(packet)], kwargs={"peers": peers}).start()


if __name__ == "__main__":
    main()
