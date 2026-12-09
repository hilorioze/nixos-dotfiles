import json
import socket
import subprocess
from collections.abc import Collection
from contextlib import suppress
from http.client import HTTPConnection
from ipaddress import ip_address
from threading import Thread
from typing import Any

WAKE_ON_LAN_PORT: int = 9

RELAY_TIMEOUT_SECONDS: int = 5


def query_tailscale(command: str, *arguments: str) -> dict[str, Any]:
    return json.loads(subprocess.check_output(["tailscale", command, "--json", *arguments], text=True))


def fetch_peers() -> list[dict[str, Any]]:
    # `status` lists the peers, but only `whois` tells their endpoints and wake macs, one peer at a time
    status: dict[str, Any] = query_tailscale("status")

    return [query_tailscale("whois", peer["TailscaleIPs"][0])["Node"] for peer in status["Peer"].values()]


def list_tailnet_addresses(peer: dict[str, Any]) -> list[str]:
    return [address.split("/")[0] for address in peer["Addresses"]]


def list_wake_macs(peer: dict[str, Any]) -> list[str]:
    return peer["Hostinfo"].get("WoLMACs", [])


def build_magic_packet(mac: str) -> bytes:
    return b"\xff" * 6 + bytes.fromhex(mac.replace(":", "")) * 16


def broadcast(packet: bytes, *, interface: str) -> None:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp_socket:
        udp_socket.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        udp_socket.setsockopt(socket.SOL_SOCKET, socket.SO_BINDTODEVICE, interface.encode())

        udp_socket.sendto(packet, ("255.255.255.255", WAKE_ON_LAN_PORT))


def list_endpoint_addresses(peer: dict[str, Any]) -> list[str]:
    return [endpoint.rsplit(":", 1)[0].strip("[]") for endpoint in peer.get("Endpoints", [])]


def list_public_addresses(peer: dict[str, Any]) -> set[str]:
    return {address for address in list_endpoint_addresses(peer) if ip_address(address).is_global}


def find_peer_api(peer: dict[str, Any]) -> str:
    port: int = next(service["Port"] for service in peer["Hostinfo"]["Services"] if service["Proto"] == "peerapi4")

    return f"{list_tailnet_addresses(peer)[0]}:{port}"


def list_relays(destination: dict[str, Any], *, peers: list[dict[str, Any]], neighbours: Collection[str]) -> list[str]:
    online_peers: list[dict[str, Any]] = [peer for peer in peers if peer["Online"] and peer is not destination]

    # hosts behind the same router have the same public address; the known neighbours, by their node names, stay behind it when a restart of the router gives it another one
    return [find_peer_api(peer) for peer in online_peers if peer["Name"] in neighbours or list_public_addresses(peer) & list_public_addresses(destination)]


def request_broadcast(mac: str, *, relay: str) -> None:
    connection: HTTPConnection = HTTPConnection(relay, timeout=RELAY_TIMEOUT_SECONDS)

    with suppress(TimeoutError):  # a sleeping device can still be online
        connection.request("POST", f"/v0/wol?mac={mac}")  # tailscaled broadcasts the magic packet on the networks of its host
        connection.getresponse()

    connection.close()


def wake_remotely(destination: dict[str, Any], *, peers: list[dict[str, Any]], neighbours: Collection[str] = ()) -> None:
    for relay in list_relays(destination, peers=peers, neighbours=neighbours):
        for mac in list_wake_macs(destination):
            Thread(target=request_broadcast, args=[mac], kwargs={"relay": relay}).start()
