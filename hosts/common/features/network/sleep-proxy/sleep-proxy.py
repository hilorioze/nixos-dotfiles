import argparse
import fcntl
import json
import os
import select
import socket
import struct
import subprocess
from base64 import b64decode, b64encode
from collections.abc import Callable
from ipaddress import IPv4Network, ip_address
from pathlib import Path
from threading import Thread
from time import monotonic
from typing import Any

from atomic_file import write_file
from tailnet_wake import broadcast, build_magic_packet, fetch_peers, list_endpoint_addresses, list_public_addresses, list_tailnet_addresses, list_wake_macs, query_tailscale
from zeroconf._dns import DNSPointer, DNSRecord, DNSService
from zeroconf._protocol.incoming import DNSIncoming
from zeroconf._protocol.outgoing import DNSOutgoing
from zeroconf.const import _FLAGS_AA, _FLAGS_QR_RESPONSE, _MDNS_ADDR, _MDNS_PORT, _TYPE_AAAA, _TYPE_ANY

ETH_P_ALL: int = 0x0003

ETH_P_ARP: int = 0x0806

ETH_P_IP: int = 0x0800

ARPHRD_ETHER: int = 1

ARPOP_REQUEST: int = 1

ARPOP_REPLY: int = 2

SIOCGIFADDR: int = 0x8915

BROADCAST_MAC: bytes = b"\xff" * 6

PROBE_INTERVAL_SECONDS: int = 1

ASLEEP_AFTER_SECONDS: int = 3

HOSTS_LIFETIME_SECONDS: int = 60

# a host still answers for a moment after it announces its sleep
ANNOUNCEMENT_GRACE_SECONDS: int = 3

# the next proxy in line takes the node when no proxy before it confirms taking it within this time
CONFIRMATION_SECONDS: int = 2

# a substitute takes its node in about 15s; a proxy that heard a confirmation gives the substitute twice that
TAKEOVER_SECONDS: int = 30

# a host withdraws all its mdns records when it drops its addresses before sleep or stops for a shutdown; a withdrawal counts only once the host stays awake this long after it
GOODBYE_SECONDS: int = 60

RUNTIME_PATH: Path = Path(os.environ["RUNTIME_DIRECTORY"])

STATE_PATH: Path = Path(os.environ["STATE_DIRECTORY"])

ADDRESSES_PATH: Path = STATE_PATH / "addresses.json"

MDNS_RECORDS_PATH: Path = STATE_PATH / "mdns-records.json"

# the tailnet states are encrypted for the proxies' ssh host keys
IDENTITY_PATH: Path = Path(os.environ["CREDENTIALS_DIRECTORY"]) / "ssh-host-key"

# the lan addresses of the wakeable hosts by mac, kept across restarts for the hosts that sleep through them
addresses: dict[str, str] = {}

# the wake macs of each tailnet host by each of them
host_macs: dict[str, list[str]] = {}

# the wake macs of each tailnet host by its name
sleeper_macs: dict[str, list[str]] = {}

# the names of the tailnet hosts by each of their tailnet addresses
host_names: dict[str, str] = {}

# the public addresses of the tailnet hosts by their full node names, the proxy's own included
public_addresses: dict[str, set[str]] = {}

last_seen: dict[str, float] = {}

# when each mac last spoke for its awake host: an arp request, or anything while its address is claimed; a nic with arp offload only answers for its sleeping host
heard_at: dict[str, float] = {}

claims: set[str] = set()

# the mdns records the wakeable hosts publish about themselves, by mac
mdns_records: dict[str, set[DNSRecord]] = {}

# the withdrawn mdns records of the awake hosts, by mac, with when they were withdrawn
mdns_goodbyes: dict[str, list[tuple[DNSRecord, float]]] = {}

# the hosts known asleep, by when they announced it
asleep_since: dict[str, float] = {}

# a host known asleep counts as awake once it speaks after this, a moment after its announcement
awake_after: dict[str, float] = {}

# when another proxy last confirmed taking each host
confirmed_at: dict[str, float] = {}

# the running substitutes, and whether each has taken its node yet
substitutes: dict[str, bool] = {}


def parse_arguments() -> argparse.Namespace:
    parser: argparse.ArgumentParser = argparse.ArgumentParser()

    parser.add_argument("--claim-interface")  # only a proxy in the lan claims addresses
    parser.add_argument("--sleep-announcement-port", type=int, required=True)
    parser.add_argument("--priority", type=int, required=True)
    parser.add_argument("--substitute-network", type=IPv4Network, required=True)
    parser.add_argument("--substitute", action="append", type=lambda argument: tuple(argument.split("=")), default=[])
    parser.add_argument("--proxy", action="append", default=[])

    return parser.parse_args()


# a host sends its tailnet state with every announcement
def find_state_path(sleeper: str) -> Path:
    return STATE_PATH / f"{sleeper}.age"


def query_ip(*arguments: str) -> list[dict[str, Any]]:
    return json.loads(subprocess.check_output(["ip", "--json", *arguments], text=True))


def run_ip(*arguments: str) -> None:
    subprocess.run(["ip", *arguments], check=True)


def find_own_address(interface: str) -> bytes:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp_socket:
        request: bytes = struct.pack("256s", interface.encode())

        return fcntl.ioctl(udp_socket.fileno(), SIOCGIFADDR, request)[20:24]  # the address of `ifr_addr`


def run_systemctl(*arguments: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(["systemctl", *arguments], capture_output=True, text=True, check=False)


def fetch_hosts() -> None:
    own_node: dict[str, Any] = query_tailscale("whois", query_tailscale("status")["Self"]["TailscaleIPs"][0])["Node"]

    host_macs.clear()
    sleeper_macs.clear()
    host_names.clear()
    public_addresses.clear()

    public_addresses[own_node["Name"]] = list_public_addresses(own_node)

    for peer in fetch_peers():
        name: str = peer["Name"].split(".")[0]  # the hostnames the hosts send may differ, as ios sends `localhost`
        macs: list[str] = list_wake_macs(peer)

        host_macs.update(dict.fromkeys(macs, macs))
        sleeper_macs[name] = macs

        host_names.update({address: name for address in list_tailnet_addresses(peer) if ip_address(address).version == 4})  # the announcements go over ipv4

        public_addresses[peer["Name"]] = list_public_addresses(peer)


def find_tailnet_address(host: str) -> str | None:
    return next((address for address, name in host_names.items() if name == host), None)


def fetch_node(address: str) -> dict[str, Any]:
    # whoever published a node last decides its endpoints; `status` has no peers' endpoints, `whois` has them
    return query_tailscale("whois", address)["Node"]


def list_holders(node: dict[str, Any], *, arguments: argparse.Namespace) -> list[str]:
    return [endpoint for endpoint in list_endpoint_addresses(node) if ip_address(endpoint) in arguments.substitute_network]


def build_arp(arp_socket: socket.socket, *, operation: int, destination: bytes, sender: tuple[bytes, bytes], target: tuple[bytes, bytes]) -> bytes:
    sender_mac, sender_address = sender
    target_mac, target_address = target
    source_mac: bytes = arp_socket.getsockname()[4]

    return destination + source_mac + struct.pack("!HHHBBH6s4s6s4s", ETH_P_ARP, ARPHRD_ETHER, ETH_P_IP, 6, 4, operation, sender_mac, sender_address, target_mac, target_address)


def build_announcement(arp_socket: socket.socket, *, mac: bytes, address: str) -> bytes:
    return build_arp(arp_socket, operation=ARPOP_REQUEST, destination=BROADCAST_MAC, sender=(mac, socket.inet_aton(address)), target=(bytes(6), socket.inet_aton(address)))


def assign(address: str, *, mac: str | None) -> None:
    # one owner per address: the newest one replaces the others
    owners: dict[str, str] = {owner: owned for owner, owned in addresses.items() if owned != address}
    if mac is not None:
        owners[mac] = address

    if owners != addresses:
        addresses.clear()
        addresses.update(owners)

        write_file(ADDRESSES_PATH, text=json.dumps(addresses))


def claim(address: str, *, arp_socket: socket.socket, claim_interface: str) -> None:
    own_mac: bytes = arp_socket.getsockname()[4]

    # the packets to the address lead to the claim interface, and `receive_arp` answers for it
    run_ip("route", "replace", f"{address}/32", "dev", claim_interface)

    # hosts that cached the sleeping nic would keep sending to it
    arp_socket.send(build_announcement(arp_socket, mac=own_mac, address=address))

    claims.add(address)


def release(address: str, *, arp_socket: socket.socket, owner: str | None) -> None:
    run_ip("route", "delete", f"{address}/32")

    # point the caches back at the owner, in case a claim crossed its own announcement
    if owner is not None:
        arp_socket.send(build_announcement(arp_socket, mac=bytes.fromhex(owner.replace(":", "")), address=address))

    claims.remove(address)


def receive_arp(arp_socket: socket.socket) -> None:
    frame, (_, _, packet_type, _, source_mac) = arp_socket.recvfrom(64)
    if packet_type == socket.PACKET_OUTGOING:
        return

    operation, sender_mac, sender_address, target_address = struct.unpack("!6xH6s4s6x4s", frame[14:42])
    mac: str = source_mac.hex(":")
    last_seen[mac] = monotonic()

    if operation == ARPOP_REQUEST:
        heard_at[mac] = monotonic()

    # the owner of a claimed address speaks, so it is awake
    if addresses.get(mac) in claims:
        heard_at[mac] = monotonic()

        release(addresses[mac], arp_socket=arp_socket, owner=mac)

    # answer for the claimed addresses, but not the probes: a host checking that an address is free takes it, be it the owner or a new host (rfc 5227)
    if operation == ARPOP_REQUEST and socket.inet_ntoa(target_address) in claims and sender_address != bytes(4):
        arp_socket.send(build_arp(arp_socket, operation=ARPOP_REPLY, destination=source_mac, sender=(arp_socket.getsockname()[4], target_address), target=(sender_mac, sender_address)))

    # only a host speaking for itself tells its own address; the proxies announce claims and restores for others
    if source_mac != sender_mac:
        return

    owner: str | None = mac if mac in host_macs else None

    # a host without an address checks that the target is free before taking it (rfc 5227)
    if sender_address == bytes(4):
        assign(socket.inet_ntoa(target_address), mac=owner)
    # any other host asking from an address uses it; the proxies' own announcements are gratuitous
    elif owner is not None or (operation == ARPOP_REQUEST and sender_address != target_address):
        assign(socket.inet_ntoa(sender_address), mac=owner)


def receive_announcement(connection: socket.socket, *, sender: str | None, arguments: argparse.Namespace) -> None:
    with connection:
        connection.settimeout(CONFIRMATION_SECONDS)  # a stalled sender would keep the thread forever
        payload: bytes = b"".join(iter(lambda: connection.recv(65536), b""))

    # another proxy confirms taking a host
    if sender in arguments.proxy:
        confirmed_at[payload.decode().strip()] = monotonic()
    # a host announces its own sleep, wherever it sleeps, with its tailnet state
    elif sender is not None and sender in dict(arguments.substitute):
        write_file(find_state_path(sender), text=payload.decode())

        if sender not in substitutes:
            asleep_since[sender] = monotonic()
            awake_after[sender] = monotonic() + ANNOUNCEMENT_GRACE_SECONDS


def accept_announcement(announcement_socket: socket.socket, *, arguments: argparse.Namespace) -> None:
    connection, (address, _) = announcement_socket.accept()

    # the tailnet vouches for its source addresses; `fetch_hosts` empties the names while it runs, so a thread could miss them
    sender: str | None = host_names.get(address)

    # a stalled or broken announcement ends only its own thread
    Thread(target=receive_announcement, args=[connection], kwargs={"sender": sender, "arguments": arguments}).start()


def receive_trigger(trigger_socket: socket.socket, *, lan_interface: str) -> None:
    destination: str = socket.inet_ntoa(trigger_socket.recv(20)[16:20])  # the destination of the ipv4 header

    # a packet sent before its address was released wakes nothing
    for mac, address in addresses.items():
        if address == destination and address in claims:
            for host_mac in host_macs[mac]:
                broadcast(build_magic_packet(host_mac), interface=lan_interface)


def open_mdns_socket(lan_interface: str) -> socket.socket:
    own_address: bytes = find_own_address(lan_interface)
    mdns_socket: socket.socket = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)

    mdns_socket.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)  # systemd-resolved listens on the port too
    mdns_socket.bind(("", _MDNS_PORT))

    mdns_socket.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, socket.inet_aton(_MDNS_ADDR) + own_address)
    mdns_socket.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, own_address)
    mdns_socket.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 255)  # receivers drop mdns packets with a lower ttl (rfc 6762)

    return mdns_socket


# the records have no json form, so each host's records go as the response it would send, kept for the hosts that sleep through a restart
def save_records() -> None:
    packets: dict[str, list[str]] = {}
    for owner, records in mdns_records.items():
        response: DNSOutgoing = DNSOutgoing(_FLAGS_QR_RESPONSE | _FLAGS_AA)
        for record in records:
            response.add_answer_at_time(record, 0)

        packets[owner] = [b64encode(packet).decode() for packet in response.packets()]

    write_file(MDNS_RECORDS_PATH, text=json.dumps(packets))


def load_records() -> None:
    for owner, packets in json.loads(MDNS_RECORDS_PATH.read_text()).items():
        records: set[DNSRecord] = mdns_records.setdefault(owner, set())
        for packet in packets:
            records.update(DNSIncoming(b64decode(packet)).answers())


def learn_records(owner: str, *, records: list[DNSRecord]) -> None:
    known: set[DNSRecord] = mdns_records.setdefault(owner, set())  # a host's first message may withdraw a record
    known_before: set[DNSRecord] = set(known)

    for record in records:
        # the proxies claim only ipv4 addresses, so a client going over ipv6 would never wake the host
        if record.type == _TYPE_AAAA:
            continue

        if record.ttl == 0:
            mdns_goodbyes.setdefault(owner, []).append((record, monotonic()))

            continue

        # a unique record replaces the others of its name and type (the cache-flush bit)
        if record.unique:
            known.difference_update([other for other in known if other.key == record.key and other.type == record.type])
        known.add(record)

        # a record published again outlives its earlier withdrawal
        mdns_goodbyes[owner] = [(withdrawn, withdrawn_at) for withdrawn, withdrawn_at in mdns_goodbyes.get(owner, []) if withdrawn != record]

    # a host repeats the same records in every response
    if known != known_before:
        save_records()


def apply_goodbyes(owner: str, *, now: float) -> None:
    expired: list[DNSRecord] = [record for record, withdrawn_at in mdns_goodbyes.get(owner, []) if now - withdrawn_at >= GOODBYE_SECONDS]
    if not expired:
        return

    mdns_records[owner].difference_update(expired)
    mdns_goodbyes[owner] = [(record, withdrawn_at) for record, withdrawn_at in mdns_goodbyes[owner] if now - withdrawn_at < GOODBYE_SECONDS]

    save_records()


# what a client asks next: the srv and txt of a service for its pointer, the addresses of a host for its srv (rfc 6763 section 12)
def find_additional_records(answers: list[DNSRecord], *, records: set[DNSRecord]) -> list[DNSRecord]:
    service_names: set[str] = {answer.alias_key for answer in answers if isinstance(answer, DNSPointer)}
    services: list[DNSService] = [record for record in records if isinstance(record, DNSService) and (record.key in service_names or record in answers)]
    names: set[str] = service_names | {service.server_key for service in services}

    return [record for record in records if record.key in names and record not in answers]


def answer_query(query: DNSIncoming, *, source: tuple[str, int], mdns_socket: socket.socket) -> None:
    # a resolver asking from another port takes a plain dns answer to that port (rfc 6762 section 6.7)
    is_legacy: bool = source[1] != _MDNS_PORT

    for mac, records in mdns_records.items():
        if addresses.get(mac) not in claims:
            continue

        answers: list[DNSRecord] = [record for record in records if any(question.key == record.key and question.type in (record.type, _TYPE_ANY) for question in query.questions)]
        if not answers:
            continue

        response: DNSOutgoing = DNSOutgoing(_FLAGS_QR_RESPONSE | _FLAGS_AA, multicast=not is_legacy, id_=query.id if is_legacy else 0)
        if is_legacy:
            for question in query.questions:
                response.add_question(question)

        # the records keep the ttls the host gave them, however long it sleeps
        for record in answers:
            response.add_answer_at_time(record, 0)
        for record in find_additional_records(answers, records=records):
            response.add_additional_answer(record)

        for packet in response.packets():
            mdns_socket.sendto(packet, source if is_legacy else (_MDNS_ADDR, _MDNS_PORT))


def receive_mdns(mdns_socket: socket.socket) -> None:
    payload, source = mdns_socket.recvfrom(9000)  # the largest mdns message (rfc 6762)
    message: DNSIncoming = DNSIncoming(payload)
    owner: str | None = next((mac for mac, address in addresses.items() if address == source[0]), None)

    # an awake host tells its own records; a probe is a host checking its names are free, such as a sleeping host coming back
    if message.is_response() and owner is not None and source[0] not in claims:
        learn_records(owner, records=message.answers())
    elif message.is_query() and not message.is_probe():
        answer_query(message, source=source, mdns_socket=mdns_socket)


def reconcile(arp_socket: socket.socket, *, claim_interface: str) -> None:
    lan_interface, _, _, _, own_mac = arp_socket.getsockname()
    own_address: bytes = find_own_address(lan_interface)
    now: float = monotonic()

    owners: dict[str, str] = {mac: address for mac, address in addresses.items() if mac in host_macs}
    for mac, address in owners.items():
        # a request from the proxy's own address: one without an address would read as another host taking the target
        arp_socket.send(build_arp(arp_socket, operation=ARPOP_REQUEST, destination=bytes.fromhex(mac.replace(":", "")), sender=(own_mac, own_address), target=(bytes(6), socket.inet_aton(address))))

        # a host is awake while any of its nics speaks
        is_awake: bool = any(now - last_seen.get(host_mac, float("-inf")) < ASLEEP_AFTER_SECONDS for host_mac in host_macs[mac])
        if is_awake and address in claims:
            release(address, arp_socket=arp_socket, owner=mac)
        elif not is_awake and address not in claims:
            claim(address, arp_socket=arp_socket, claim_interface=claim_interface)

        # the withdrawals right before a sleep don't count
        if is_awake:
            apply_goodbyes(mac, now=now)
        else:
            mdns_goodbyes.pop(mac, None)

    # the addresses that went to other hosts or whose hosts left the tailnet
    for address in claims - set(owners.values()):
        release(address, arp_socket=arp_socket, owner=None)


def forget_sleep(sleeper: str) -> None:
    asleep_since.pop(sleeper, None)
    awake_after.pop(sleeper, None)


# the keys and identity with default settings, so a substitute serves, routes and runs nothing of the host's
def reduce_state(state: dict[str, str]) -> dict[str, str]:
    profile: str = b64decode(state["_current-profile"]).decode()
    preferences: dict[str, Any] = json.loads(b64decode(state[profile]))
    substitute_preferences: dict[str, Any] = {"ControlURL": preferences["ControlURL"], "Hostname": preferences["Hostname"], "WantRunning": True, "Config": preferences["Config"]}

    return {"_machinekey": state["_machinekey"], "_current-profile": state["_current-profile"], "_profiles": state["_profiles"], profile: b64encode(json.dumps(substitute_preferences).encode()).decode()}


def send_confirmation(sleeper: str, *, address: str, port: int) -> None:
    with socket.create_connection((address, port), timeout=CONFIRMATION_SECONDS) as connection:
        connection.sendall(f"{sleeper}\n".encode())


def start_substitute(sleeper: str, *, address: str, arguments: argparse.Namespace) -> None:
    state: dict[str, str] = json.loads(subprocess.run(["age", "--decrypt", "--identity", IDENTITY_PATH, find_state_path(sleeper)], capture_output=True, check=True).stdout)

    # the runtime folder is in memory
    write_file(RUNTIME_PATH / f"{sleeper}.state", text=json.dumps(reduce_state(state)))

    # the substitute wakes the host through the peers of the network it published last, by the macs it publishes or speaks from
    node: dict[str, Any] = fetch_node(address)
    write_file(RUNTIME_PATH / f"{sleeper}.json", text=json.dumps({**node, "Hostinfo": {**node["Hostinfo"], "WoLMACs": sleeper_macs[sleeper]}}))

    # the hosts behind the same router, which the substitute still asks once a restart of the router gives them another public address
    write_file(RUNTIME_PATH / f"{sleeper}.neighbours.json", text=json.dumps([name for name, public in public_addresses.items() if public & list_public_addresses(node)]))

    # the substitute publishes the host's wake macs as its own
    write_file(RUNTIME_PATH / f"{sleeper}.env", text=f"TS_WAKE_MAC={','.join(sleeper_macs[sleeper])}\n")

    run_systemctl("start", "--no-block", f"container@{sleeper}.service")

    for proxy_address, name in host_names.items():
        if name in arguments.proxy:
            Thread(target=send_confirmation, args=[sleeper], kwargs={"address": proxy_address, "port": arguments.sleep_announcement_port}).start()  # an offline proxy holds up only its own confirmation

    substitutes[sleeper] = False


def stop_substitute(sleeper: str) -> None:
    run_systemctl("stop", "--no-block", f"container@{sleeper}.service")

    (RUNTIME_PATH / f"{sleeper}.state").unlink()

    del substitutes[sleeper]
    forget_sleep(sleeper)


def reconcile_substitutes(arguments: argparse.Namespace) -> None:
    now: float = monotonic()

    for sleeper, own_address in arguments.substitute:
        # a device may be declared before it joins the tailnet
        address: str | None = find_tailnet_address(sleeper)
        if address is None:
            continue

        heard: float = max((heard_at.get(mac, float("-inf")) for mac in sleeper_macs.get(sleeper, [])), default=float("-inf"))
        is_awake: bool = heard > awake_after.get(sleeper, float("-inf"))

        if sleeper in substitutes:
            holders: list[str] = list_holders(fetch_node(address), arguments=arguments)
            if own_address in holders:
                substitutes[sleeper] = True

            # the host is back on the network, or it or another substitute published the node since
            if is_awake or (substitutes[sleeper] and own_address not in holders):
                stop_substitute(sleeper)
        elif sleeper in asleep_since:
            if is_awake:
                forget_sleep(sleeper)

                continue

            # the proxies before this one get their turns first; a confirmed one gets the whole takeover
            if now - confirmed_at.get(sleeper, float("-inf")) < TAKEOVER_SECONDS or now - asleep_since[sleeper] < arguments.priority * CONFIRMATION_SECONDS:
                continue

            # another proxy's substitute took the node, and this proxy waits for the host's next sleep
            if list_holders(fetch_node(address), arguments=arguments):
                forget_sleep(sleeper)
            else:
                start_substitute(sleeper, address=address, arguments=arguments)


def main() -> None:
    arguments: argparse.Namespace = parse_arguments()

    announcement_socket: socket.socket = socket.create_server(("", arguments.sleep_announcement_port))

    # what reads each socket, and what runs every probe interval
    receivers: dict[socket.socket, Callable[[], None]] = {announcement_socket: lambda: accept_announcement(announcement_socket, arguments=arguments)}
    reconcilers: list[Callable[[], None]] = [lambda: reconcile_substitutes(arguments)]

    fetch_hosts()
    fetched_at: float = monotonic()

    if arguments.claim_interface is not None:
        lan_interface: str = query_ip("route", "show", "default")[0]["dev"]

        arp_socket: socket.socket = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(ETH_P_ARP))
        arp_socket.bind((lan_interface, ETH_P_ARP))

        # the claimed addresses lead to the claim interface, where the firewall lets only the triggers through; the kernel shows packets it sends only to sockets of all protocols
        trigger_socket: socket.socket = socket.socket(socket.AF_PACKET, socket.SOCK_DGRAM, socket.htons(ETH_P_ALL))
        trigger_socket.bind((arguments.claim_interface, ETH_P_ALL))

        mdns_socket: socket.socket = open_mdns_socket(lan_interface)

        receivers |= {
            arp_socket: lambda: receive_arp(arp_socket),
            trigger_socket: lambda: receive_trigger(trigger_socket, lan_interface=lan_interface),
            mdns_socket: lambda: receive_mdns(mdns_socket),
        }
        reconcilers.insert(0, lambda: reconcile(arp_socket, claim_interface=arguments.claim_interface))  # the substitutes see the hosts awake by the arp

        if ADDRESSES_PATH.exists():
            addresses.update(json.loads(ADDRESSES_PATH.read_text()))

        if MDNS_RECORDS_PATH.exists():
            load_records()

        # the hosts the kernel talked to lately, so the first start knows hosts asleep already
        for neighbour in query_ip("--family", "inet", "neigh", "show", "dev", lan_interface):
            if neighbour.get("lladdr") in host_macs:
                assign(neighbour["dst"], mac=neighbour["lladdr"])

        # wait out a whole silence before the first claims, so the hosts awake at the start answer the probes first
        last_seen.update(dict.fromkeys(addresses, monotonic()))

    # the substitutes started by the previous run may still be taking their nodes
    substitutes.update({sleeper: False for sleeper, _ in arguments.substitute if run_systemctl("is-active", f"container@{sleeper}.service").returncode == 0})

    reconciled_at: float = float("-inf")
    while True:
        if monotonic() - reconciled_at >= PROBE_INTERVAL_SECONDS:
            # the hosts change rarely, and fetching them takes a call per peer
            if monotonic() - fetched_at >= HOSTS_LIFETIME_SECONDS:
                fetch_hosts()
                fetched_at = monotonic()

            for reconciler in reconcilers:
                reconciler()
            reconciled_at = monotonic()

        for readable in select.select(list(receivers), [], [], max(reconciled_at + PROBE_INTERVAL_SECONDS - monotonic(), 0))[0]:
            receivers[readable]()


if __name__ == "__main__":
    main()
