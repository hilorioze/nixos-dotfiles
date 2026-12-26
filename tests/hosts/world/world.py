import datetime
import functools
import http.client
import ipaddress
import json
import os
import select
import socket
import ssl
import tempfile
import threading
import time
import uuid
from email import message_from_bytes
from email.message import EmailMessage
from email.policy import HTTP
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import cast
from urllib.parse import SplitResult, parse_qs, urlsplit

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID
from dnslib import AAAA, NS, QTYPE, RR, SOA, TXT, A, DNSRecord
from dnslib.server import BaseResolver, DNSHandler, DNSServer

CERTIFICATE_AUTHORITY: Path = Path(os.environ["CERTIFICATE_AUTHORITY"])

CA_CERTIFICATE: x509.Certificate = x509.load_pem_x509_certificate((CERTIFICATE_AUTHORITY / "ca.crt").read_bytes())
CA_KEY: ec.EllipticCurvePrivateKey = cast("ec.EllipticCurvePrivateKey", serialization.load_pem_private_key((CERTIFICATE_AUTHORITY / "ca.key").read_bytes(), password=None))  # the test makes an ec key

ADDRESS_IPV4: str = os.environ["ADDRESS_IPV4"]
ADDRESS_IPV6: str = os.environ["ADDRESS_IPV6"]

# name -> address of a program that serves the name over plain tcp after the tls is taken off
TLS_TUNNELS: dict[str, tuple[str, int]] = {name: (address.rsplit(":", 1)[0], int(address.rsplit(":", 1)[1])) for name, address in json.loads(os.environ["TLS_TUNNELS"]).items()}

# address of `telegram.py`
TELEGRAM_ADDRESS: tuple[str, int] = ("127.0.0.1", 8443)

# name -> https origin and path renames of a program the requests to the name are passed on to
PROXY_ORIGINS: dict[str, dict[str, object]] = json.loads(os.environ["PROXY_ORIGINS"])

# owner/repository -> the commit its default branch points at, that commit's tree and its tarball
GITHUB_REPOSITORIES: dict[str, dict[str, str]] = json.loads(os.environ["GITHUB_REPOSITORIES"])

CLOUDFLARE_ZONE_ID: str = "0" * 32

# id -> dns record the cloudflare api keeps; the dns server answers txt queries from them
cloudflare_records: dict[str, dict[str, object]] = {}
cloudflare_records_lock: threading.Lock = threading.Lock()


def zone_of(name: str) -> str:
    return ".".join(name.rstrip(".").split(".")[-2:])


class WorldResolver(BaseResolver):
    def resolve(self, request: DNSRecord, handler: DNSHandler) -> DNSRecord:
        del handler

        reply: DNSRecord = request.reply()
        name: str = str(request.q.qname).rstrip(".")
        kind: str = QTYPE[request.q.qtype]
        zone: str = zone_of(name)

        start_of_authority: RR = RR(zone, QTYPE.SOA, rdata=SOA(f"ns.{zone}", f"hostmaster.{zone}", (1, 3600, 600, 86400, 60)), ttl=60)

        if kind == "A":
            reply.add_answer(RR(name, QTYPE.A, rdata=A(ADDRESS_IPV4), ttl=60))
        elif kind == "AAAA":
            reply.add_answer(RR(name, QTYPE.AAAA, rdata=AAAA(ADDRESS_IPV6), ttl=60))
        elif kind == "TXT":
            with cloudflare_records_lock:
                # cloudflare keeps txt content in the quotes of its zone file form
                contents: list[str] = [str(record["content"]).removeprefix('"').removesuffix('"') for record in cloudflare_records.values() if record["type"] == "TXT" and record["name"] == name]

            for content in contents:
                reply.add_answer(RR(name, QTYPE.TXT, rdata=TXT(content), ttl=60))
        elif kind == "SOA" and name == zone:
            reply.add_answer(start_of_authority)
        elif kind == "NS" and name == zone:
            reply.add_answer(RR(zone, QTYPE.NS, rdata=NS(f"ns.{zone}"), ttl=60))

        # an empty answer names its zone, so a lookup of the zone that holds a name ends here
        if not reply.rr:
            reply.add_auth(start_of_authority)

        return reply


def mint_context(name: str) -> ssl.SSLContext:
    key: ec.EllipticCurvePrivateKey = ec.generate_private_key(ec.SECP256R1())
    now: datetime.datetime = datetime.datetime.now(tz=datetime.UTC)

    try:
        alternative_name: x509.GeneralName = x509.IPAddress(ipaddress.ip_address(name))
    except ValueError:
        alternative_name = x509.DNSName(name)

    certificate: x509.Certificate = (
        x509
        .CertificateBuilder()
        .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, name)]))
        .issuer_name(CA_CERTIFICATE.subject)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=30))
        .add_extension(x509.SubjectAlternativeName([alternative_name]), critical=False)
        .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
        .add_extension(x509.KeyUsage(digital_signature=True, content_commitment=False, key_encipherment=False, data_encipherment=False, key_agreement=False, key_cert_sign=False, crl_sign=False, encipher_only=False, decipher_only=False), critical=True)
        .add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]), critical=False)
        .add_extension(x509.SubjectKeyIdentifier.from_public_key(key.public_key()), critical=False)
        .add_extension(x509.AuthorityKeyIdentifier.from_issuer_public_key(CA_KEY.public_key()), critical=False)
        .sign(CA_KEY, hashes.SHA256())
    )

    # `load_cert_chain` reads only files
    with tempfile.NamedTemporaryFile(suffix=".pem") as chain:
        chain.write(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
        chain.write(certificate.public_bytes(serialization.Encoding.PEM))
        chain.flush()

        context: ssl.SSLContext = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(chain.name)

    return context


class NamedSSLSocket(ssl.SSLSocket):
    requested_name: str | None = None


# the callback `ssl` calls during the handshake, with the name the client asked for
def pick_certificate(connection: ssl.SSLSocket | ssl.SSLObject, name: str | None, context: ssl.SSLContext, *, local_address: str) -> None:
    del context

    # a client that dials an address sends no name, so the certificate names the address it reached
    connection.context = mint_context(name or local_address)

    cast("NamedSSLSocket", connection).requested_name = name


class DualStackServer(ThreadingHTTPServer):
    address_family = socket.AF_INET6

    def server_bind(self) -> None:
        self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)

        self.socket.setsockopt(socket.SOL_IP, socket.IP_TRANSPARENT, 1)  # without it the kernel drops ipv4 connections to addresses that aren't the machine's own

        super().server_bind()


class SecureServer(DualStackServer):
    # runs in the connection's thread
    def finish_request(self, request: socket.socket, client_address: tuple[str, int, int, int]) -> None:  # pyright: ignore[reportIncompatibleMethodOverride] # a tcp server never gets the tuple of udp requests
        # telegram's clients speak mtproto on the port of https; its abridged transport starts with this byte, a tls handshake with 0x16
        if request.recv(1, socket.MSG_PEEK) == b"\xef":
            with socket.create_connection(TELEGRAM_ADDRESS) as backend:
                tunnel(client=request, backend=backend)

            return

        address: ipaddress.IPv6Address = ipaddress.IPv6Address(request.getsockname()[0])
        local_address: str = str(address.ipv4_mapped or address)

        context: ssl.SSLContext = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.sslsocket_class = NamedSSLSocket
        context.sni_callback = functools.partial(pick_certificate, local_address=local_address)

        with context.wrap_socket(request, server_side=True) as secure_request:
            super().finish_request(secure_request, client_address)


# passes bytes both ways until either side closes
def tunnel(*, client: socket.socket, backend: socket.socket) -> None:
    peers: dict[socket.socket, socket.socket] = {client: backend, backend: client}

    while True:
        # bytes the tls layer already decrypted don't make the socket readable
        readable: list[socket.socket] = [client] if isinstance(client, ssl.SSLSocket) and client.pending() else select.select(list(peers), [], [])[0]

        for source in readable:
            if not (data := source.recv(65536)):
                return

            peers[source].sendall(data)


def cloudflare_envelope(result: object) -> dict[str, object]:
    envelope: dict[str, object] = {"success": True, "errors": [], "messages": [], "result": result}
    if isinstance(result, list):
        envelope["result_info"] = {"page": 1, "per_page": 100, "count": len(result), "total_count": len(result), "total_pages": 1}

    return envelope


# the parts of cloudflare's v4 api that keep dns records of a zone named by the last two labels of a name
def answer_cloudflare(*, method: str, path: str, query: dict[str, list[str]], body: dict[str, object]) -> dict[str, object] | None:
    parts: list[str] = path.removeprefix("/client/v4/").split("/")

    if parts == ["user", "tokens", "verify"]:
        return cloudflare_envelope({"id": CLOUDFLARE_ZONE_ID, "status": "active"})

    if parts == ["zones"]:
        name: str = query.get("name", [""])[0]

        return cloudflare_envelope([{"id": CLOUDFLARE_ZONE_ID, "name": name, "status": "active"}] if name == zone_of(name) else [])

    if parts[:1] != ["zones"] or parts[2:3] != ["dns_records"]:
        return None

    with cloudflare_records_lock:
        if method == "GET":
            return cloudflare_envelope([record for record in cloudflare_records.values() if all(str(record.get(key)) == values[0] for key, values in query.items() if key in ("name", "type", "content"))])

        if method == "POST":
            record_id: str = uuid.uuid4().hex
            cloudflare_records[record_id] = {"zone_id": CLOUDFLARE_ZONE_ID, **body, "id": record_id}

            return cloudflare_envelope(cloudflare_records[record_id])

        if method == "DELETE":
            cloudflare_records.pop(parts[3], None)

            return cloudflare_envelope({"id": parts[3]})

        cloudflare_records[parts[3]] = {**cloudflare_records[parts[3]], **body}

        return cloudflare_envelope(cloudflare_records[parts[3]])


# the tp-link cloud the tapo app signs in to: an account without cameras or notifications
def answer_tplink(*, path: str) -> dict[str, object]:
    results: dict[str, dict[str, object]] = {
        "login": {"token": "0" * 32},
        "getDeviceList": {"deviceList": []},
        "getAppNotificationByPage": {"notifications": [], "hasNextPage": False},
    }

    return {"error_code": 0, "result": results.get(path.rsplit("/", 1)[1], {})}


# telegram's bot api for a bot nobody writes to
def answer_telegram(*, path: str, query: dict[str, list[str]]) -> dict[str, object]:
    method: str = path.rsplit("/", 1)[1].lower()
    if method == "getme":
        return {"ok": True, "result": {"id": 1000000000, "is_bot": True, "first_name": "host-vm-check", "username": "host_vm_check_bot"}}

    if method == "getupdates":
        time.sleep(int(query.get("timeout", ["0"])[0]))  # the api holds the request until an update comes or the time runs out

        return {"ok": True, "result": []}

    return {"ok": True, "result": True}


# the two calls nix makes to fetch a `github:` flake: the commit a branch points at, then its tarball
def answer_github(*, path: str) -> tuple[bytes, str] | None:
    parts: list[str] = path.removeprefix("/repos/").split("/")

    repository: dict[str, str] | None = GITHUB_REPOSITORIES.get("/".join(parts[:2]))
    if repository is None:
        return None

    if parts[2] == "commits":
        return json.dumps({"sha": repository["rev"], "commit": {"tree": {"sha": repository["tree"]}}}).encode(), "application/json"

    return Path(repository["tarball"]).read_bytes(), "application/x-gzip"


class Handler(BaseHTTPRequestHandler):
    # keep connections between requests, like the servers it stands in for
    protocol_version = "HTTP/1.1"

    def handle(self) -> None:
        if isinstance(self.request, NamedSSLSocket) and (address := TLS_TUNNELS.get(self.request.requested_name or "")):
            with socket.create_connection(address) as backend:
                tunnel(client=self.request, backend=backend)

            return

        super().handle()

    def answer(self) -> None:
        url: SplitResult = urlsplit(self.path)
        host: str = self.headers.get("Host", "").split(":")[0]

        length: int = int(self.headers.get("Content-Length", 0))
        body: bytes = self.rfile.read(length)

        if origin := PROXY_ORIGINS.get(host):
            self.pass_on(origin=origin, body=body)

            return

        if url.path == "/cdn-cgi/trace":
            self.send_body(f"ip={self.client_address[0].removeprefix('::ffff:')}\n".encode(), content_type="text/plain")

            return

        if host == "api.cloudflare.com" and (response := answer_cloudflare(method=self.command, path=url.path, query=parse_qs(url.query), body=json.loads(body) if body else {})):
            self.send_body(json.dumps(response).encode(), content_type="application/json")

            return

        # the issuer of github actions' oidc tokens; no run here signs one
        if host == "token.actions.githubusercontent.com":
            issuer: str = f"https://{host}"
            self.send_body(json.dumps({"issuer": issuer, "jwks_uri": f"{issuer}/.well-known/jwks"} if url.path == "/.well-known/openid-configuration" else {"keys": []}).encode(), content_type="application/json")

            return

        if host == "api.github.com" and (github_response := answer_github(path=url.path)):
            self.send_body(github_response[0], content_type=github_response[1])

            return

        # lampac downloads torrserver at start and crashes without it; this one only stays running
        if host == "github.com" and url.path.startswith("/YouROK/TorrServer/releases/"):
            self.send_body(b"#!/bin/sh\nexec sleep infinity\n", content_type="application/octet-stream")

            return

        # the cookie export of a host's cookie browser; an empty jar in yt-dlp's file format
        if host.startswith("cookies."):
            self.send_body(b"# Netscape HTTP Cookie File\n", content_type="text/plain")

            return

        if host.endswith(".tplinkcloud.com"):
            self.send_body(json.dumps(answer_tplink(path=url.path)).encode(), content_type="application/json")

            return

        if host == "api.telegram.org":
            self.send_body(json.dumps(answer_telegram(path=url.path, query={**parse_qs(url.query), **self.parse_form(body)})).encode(), content_type="application/json")

            return

        # fluent-bit sends refused logs again without end
        if url.path == "/loki/api/v1/push":
            self.send_response(204)
            self.end_headers()

            return

        # twitch is down: its client waits and tries again, while a page without a session cookie ends it
        if host.endswith("twitch.tv"):
            self.send_error(503)

            return

        # the home router's list of the lan hosts it sees; an empty one
        if url.path == "/api/v1/hosts":
            self.send_body(json.dumps([{"hosts": {"list": []}}]).encode(), content_type="application/json")

            return

        self.send_error(404)

    # the fields of a form or json body
    def parse_form(self, body: bytes) -> dict[str, list[str]]:
        message: EmailMessage = cast("EmailMessage", message_from_bytes(b"Content-Type: " + self.headers.get("Content-Type", "").encode() + b"\r\n\r\n" + body, policy=HTTP))
        if message.is_multipart():
            return {str(part.get_param("name", header="content-disposition")): [part.get_content()] for part in message.iter_parts()}

        if message.get_content_type() == "application/json":
            return {name: [str(value)] for name, value in json.loads(body or b"{}").items()}

        return parse_qs(body.decode())

    def pass_on(self, *, origin: dict[str, object], body: bytes) -> None:
        target: SplitResult = urlsplit(str(origin["url"]))
        paths: dict[str, str] = cast("dict[str, str]", origin["paths"])

        connection: http.client.HTTPSConnection = http.client.HTTPSConnection(target.netloc, context=ssl.create_default_context(cafile=CERTIFICATE_AUTHORITY / "ca.crt"))
        connection.request(self.command, paths.get(self.path, self.path), body=body, headers=dict(self.headers))
        response: http.client.HTTPResponse = connection.getresponse()

        body = response.read()

        self.send_response(response.status)
        for header, value in response.getheaders():
            if header.lower() not in ("connection", "content-length", "transfer-encoding"):
                self.send_header(header, value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()

        self.wfile.write(body)

    def send_body(self, body: bytes, *, content_type: str) -> None:
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()

        self.wfile.write(body)

    do_GET = do_HEAD = do_POST = do_PUT = do_PATCH = do_DELETE = answer


def main() -> None:
    # dnsmasq answers the clients from the addresses they asked and passes every query here
    for tcp in (False, True):
        DNSServer(WorldResolver(), address="127.0.0.1", port=5353, tcp=tcp).start_thread()

    plain: DualStackServer = DualStackServer(("::", 80), Handler)
    threading.Thread(target=plain.serve_forever, daemon=True).start()

    secure: SecureServer = SecureServer(("::", 443), Handler)
    secure.serve_forever()


if __name__ == "__main__":
    main()
