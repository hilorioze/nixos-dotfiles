import argparse
import json
import re
import socket
import subprocess
from contextlib import suppress
from functools import lru_cache
from http.client import HTTPConnection
from ipaddress import ip_address
from pathlib import Path
from threading import Thread
from time import monotonic
from typing import Any

WAKE_ON_LAN_PORT: int = 9

PEERS_LIFETIME_SECONDS: int = 60

RELAY_TIMEOUT_SECONDS: int = 5


def parse_arguments() -> argparse.Namespace:
    parser: argparse.ArgumentParser = argparse.ArgumentParser()

    parser.add_argument("--nflog-group", type=int, required=True)

    return parser.parse_args()


def parse_destination(packet: str) -> str:
    # `IP 100.64.0.1.49152 > 100.64.0.2.22: Flags [S], ...` or `IP6 fd7a::1 > fd7a::2: ICMP6, echo request, ...`
    return re.findall(r"> ((?:\d+\.){3}\d+|[\da-f:]+[\da-f])", packet)[0]


def query_tailscale(command: str, *arguments: str) -> dict[str, Any]:
    return json.loads(subprocess.check_output(["tailscale", command, "--json", *arguments], text=True))


@lru_cache(maxsize=1)
def fetch_peers(_period: int) -> list[dict[str, Any]]:
    status: dict[str, Any] = query_tailscale("status")

    return [query_tailscale("whois", peer["TailscaleIPs"][0])["Node"] for peer in status["Peer"].values()]


def list_tailnet_addresses(peer: dict[str, Any]) -> list[str]:
    return [address.split("/")[0] for address in peer["Addresses"]]


def list_endpoint_addresses(peer: dict[str, Any]) -> list[str]:
    return [endpoint.rsplit(":", 1)[0].strip("[]") for endpoint in peer.get("Endpoints", [])]


def list_local_addresses(peer: dict[str, Any]) -> list[str]:
    return [address for address in list_endpoint_addresses(peer) if ip_address(address).is_private]


def list_public_addresses(peer: dict[str, Any]) -> set[str]:
    return {address for address in list_endpoint_addresses(peer) if ip_address(address).is_global}


def find_peer_api(peer: dict[str, Any]) -> str:
    port: int = next(service["Port"] for service in peer["Hostinfo"]["Services"] if service["Proto"] == "peerapi4")

    return f"{list_tailnet_addresses(peer)[0]}:{port}"


def list_relays(destination: dict[str, Any], *, peers: list[dict[str, Any]]) -> list[str]:
    online_peers: list[dict[str, Any]] = [peer for peer in peers if peer["Online"] and peer is not destination]

    # hosts behind the same router have the same public address
    return [find_peer_api(peer) for peer in online_peers if list_public_addresses(peer) & list_public_addresses(destination)]


def list_connected_interfaces() -> list[str]:
    return [path.parent.name for path in Path("/sys/class/net").glob("*/device") if (path.parent / "operstate").read_text().strip() == "up"]


def build_magic_packet(mac: str) -> bytes:
    return b"\xff" * 6 + bytes.fromhex(mac.replace(":", "")) * 16


def broadcast(packet: bytes, *, interface: str) -> None:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp_socket:
        udp_socket.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        udp_socket.setsockopt(socket.SOL_SOCKET, socket.SO_BINDTODEVICE, interface.encode())

        udp_socket.sendto(packet, ("255.255.255.255", WAKE_ON_LAN_PORT))


def request_broadcast(mac: str, *, relay: str) -> None:
    connection: HTTPConnection = HTTPConnection(relay, timeout=RELAY_TIMEOUT_SECONDS)

    with suppress(TimeoutError):  # a sleeping device can still be online
        connection.request("POST", f"/v0/wol?mac={mac}")  # tailscaled broadcasts the magic packet on the networks of its host
        connection.getresponse()

    connection.close()


def list_wake_macs(peer: dict[str, Any]) -> list[str]:
    return peer["Hostinfo"].get("WoLMACs", [])


def wake_locally(destination: dict[str, Any]) -> None:
    for mac in list_wake_macs(destination):
        for interface in list_connected_interfaces():
            broadcast(build_magic_packet(mac), interface=interface)


def wake_remotely(destination: dict[str, Any], *, peers: list[dict[str, Any]]) -> None:
    for relay in list_relays(destination, peers=peers):
        for mac in list_wake_macs(destination):
            Thread(target=request_broadcast, args=[mac], kwargs={"relay": relay}).start()


def wake_address(address: str) -> None:
    period: int = int(monotonic() // PEERS_LIFETIME_SECONDS)  # a new value makes the cache fetch the peers again

    peers: list[dict[str, Any]] = fetch_peers(period)

    for peer in peers:
        if address in list_tailnet_addresses(peer) + list_local_addresses(peer):
            wake_locally(peer)

        if address in list_tailnet_addresses(peer):  # hosts of other networks can have the same local address
            wake_remotely(peer, peers=peers)


def main() -> None:
    arguments: argparse.Namespace = parse_arguments()

    capture_command: list[str] = ["tcpdump", f"--interface=nflog:{arguments.nflog_group}", "--immediate-mode", "-l", "-n", "-t"]

    with subprocess.Popen(capture_command, stdout=subprocess.PIPE, text=True) as capture:
        assert capture.stdout is not None  # `stdout=PIPE` always opens it

        for packet in capture.stdout:
            Thread(target=wake_address, args=[parse_destination(packet)]).start()


if __name__ == "__main__":
    main()
