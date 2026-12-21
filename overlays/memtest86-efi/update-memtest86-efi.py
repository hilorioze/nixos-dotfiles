import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

from atomic_file import write_file
from signify.authenticode import TRUSTED_CERTIFICATE_STORE, AuthenticodeFile
from signify.x509 import Certificate, CertificateStore
from virt.firmware.efi import certs

MEMTEST_SOURCE: Path = Path("overlays/memtest86-efi/source.json")


def download(url: str, *, user_agent: str) -> bytes:
    request: urllib.request.Request = urllib.request.Request(url, headers={"User-Agent": user_agent})
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read()


def prefetch_release(user_agent: str) -> dict[str, str]:
    with tempfile.TemporaryDirectory() as directory:
        archive: Path = Path(directory) / "memtest86-usb.zip"
        archive.write_bytes(download("https://www.memtest86.com/downloads/memtest86-usb.zip", user_agent=user_agent))

        return json.loads(subprocess.check_output(["nix", "store", "prefetch-file", "--json", "--unpack", "--name", "source", archive.as_uri()]))


def build_candidate(*, version: str, source: str) -> Path:
    expression: str = """
      let
        flake = builtins.getFlake (toString ./.);
      in
        flake.packages.${builtins.currentSystem}.memtest86-efi.overrideAttrs {
          version = builtins.getEnv "MEMTEST86_VERSION";
          src = builtins.storePath (builtins.getEnv "MEMTEST86_SOURCE");
        }
    """
    environment: dict[str, str] = os.environ | {"NIXPKGS_ALLOW_UNFREE": "1", "MEMTEST86_VERSION": version, "MEMTEST86_SOURCE": source}

    return Path(subprocess.check_output(["nix", "build", "--impure", "--no-link", "--print-out-paths", "--expr", expression], env=environment, text=True).strip())


def verify_uefi_signature(efi: Path) -> None:
    authority: Certificate = Certificate.from_pem(Path(certs.MS_3RD_2023).read_bytes())
    store: CertificateStore = TRUSTED_CERTIFICATE_STORE | CertificateStore([authority], trusted=True)  # the timestamp uses a separate microsoft root

    with efi.open("rb") as file:
        for _, _, chains in AuthenticodeFile.from_stream(file).verify(signature_types="embedded", trusted_certificate_store=store):
            if any(authority in chain for chain in chains):
                return

    raise ValueError(f"Missing signing authority: {authority.subject}")


def main() -> None:
    user_agent: str = sys.argv[1]

    changelog: str = download("https://www.memtest86.com/whats-new.html", user_agent=user_agent).decode()
    release: str
    build: str
    release, build = next(re.finditer(r"Version (\d+\.\d+) \(Build (\d+)\)", changelog)).groups()
    version: str = f"{release}.{build}"

    current: dict[str, str] = json.loads(MEMTEST_SOURCE.read_text())
    if tuple(map(int, version.split("."))) <= tuple(map(int, current["version"].split("."))):
        return

    source: dict[str, str] = prefetch_release(user_agent)
    if source["hash"] == current["hash"]:
        return

    package: Path = build_candidate(version=version, source=source["storePath"])
    verify_uefi_signature(package / "BOOTX64.efi")

    write_file(MEMTEST_SOURCE, text=json.dumps({"version": version, "hash": source["hash"]}, indent=2) + "\n")


if __name__ == "__main__":
    main()
