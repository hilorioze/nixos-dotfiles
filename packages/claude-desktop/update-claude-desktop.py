import base64
import json
import re
import urllib.request

SOURCES_PATH: str = "packages/claude-desktop/sources.json"  # nix-update runs update scripts from the repository root

PACKAGES_URL: str = "https://downloads.claude.ai/claude-desktop/apt/stable/dists/stable/main/binary-amd64/Packages"


def fetch_packages() -> list[dict[str, str]]:
    with urllib.request.urlopen(PACKAGES_URL) as response:
        index: str = response.read().decode()

    return [dict(re.findall(r"^([\w-]+): (.+)$", entry, re.MULTILINE)) for entry in index.strip().split("\n\n")]


def parse_version_numbers(package: dict[str, str]) -> list[int]:
    return [int(number) for number in package["Version"].split(".")]


def convert_hash(hex_digest: str) -> str:
    return "sha256-" + base64.b64encode(bytes.fromhex(hex_digest)).decode()


def main() -> None:
    packages: list[dict[str, str]] = [package for package in fetch_packages() if package["Package"] == "claude-desktop"]
    latest: dict[str, str] = max(packages, key=parse_version_numbers)

    with open(SOURCES_PATH, "w") as file:
        json.dump({"version": latest["Version"], "hash": convert_hash(latest["SHA256"])}, file, indent=2)
        file.write("\n")


if __name__ == "__main__":
    main()
