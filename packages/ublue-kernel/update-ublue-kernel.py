import json
import re
import subprocess
import urllib.parse
import urllib.request
from typing import Any

SOURCES_PATH: str = "packages/ublue-kernel/sources.json"  # nix-update runs update scripts from the repository root

REGISTRY_URL: str = "https://ghcr.io"
KERNEL_IMAGE: str = "ublue-os/akmods"
NVIDIA_IMAGE: str = "ublue-os/akmods-nvidia-open"

TAG_PATTERN: re.Pattern[str] = re.compile(r"ogc-\d+-(.+\.x86_64)")


def open_registry_url(url: str) -> Any:
    request: urllib.request.Request = urllib.request.Request(url, headers={"Accept": "application/vnd.oci.image.manifest.v1+json"})
    request.add_unredirected_header("Authorization", "Bearer QQ==")  # ghcr wants any token even for public images, the storage it redirects to wants none

    return urllib.request.urlopen(request)


def fetch_tags(image: str) -> set[str]:
    tags: set[str] = set()
    url: str | None = f"{REGISTRY_URL}/v2/{image}/tags/list?n=1000"

    while url:
        with open_registry_url(url) as response:
            tags |= set(json.load(response)["tags"])

            next_page: re.Match[str] | None = re.search(r"<(.+?)>", response.headers.get("Link", ""))

        url = urllib.parse.urljoin(REGISTRY_URL, next_page[1]) if next_page else None

    return tags


def fetch_manifest(image: str, *, tag: str) -> dict[str, Any]:
    with open_registry_url(f"{REGISTRY_URL}/v2/{image}/manifests/{tag}") as response:
        return json.load(response)


def fetch_labels(image: str, *, manifest: dict[str, Any]) -> dict[str, str]:
    with open_registry_url(f"{REGISTRY_URL}/v2/{image}/blobs/{manifest['config']['digest']}") as response:
        return json.load(response)["config"]["Labels"]


def parse_nvidia_version(labels: dict[str, str]) -> str:
    evr: str = json.loads(labels["io.github.ublue-os.akmods.fingerprint-inputs"])["nvidia_akmod_evr"]

    return evr.split(":")[-1].split("-")[0]  # 3:620.73.04-1.fc45


def parse_layer_digest(manifest: dict[str, Any]) -> str:
    (layer,) = manifest["layers"]

    return layer["digest"].removeprefix("sha256:")


def parse_version_numbers(tag: str) -> list[int]:
    return [int(number) for number in re.findall(r"\d+", parse_kernel_version(tag))]


def parse_kernel_version(tag: str) -> str:
    return TAG_PATTERN.sub(r"\1", tag)


def prefetch(url: str, *arguments: str) -> str:
    output: str = subprocess.run(["nix", "store", "prefetch-file", "--json", *arguments, url], check=True, stdout=subprocess.PIPE, text=True).stdout

    return json.loads(output)["hash"]


def fetch_nvidia_source(version: str) -> dict[str, str]:
    return {
        "version": version,
        "hash": prefetch(f"https://us.download.nvidia.com/XFree86/Linux-x86_64/{version}/NVIDIA-Linux-x86_64-{version}.run"),
        "openHash": prefetch(f"https://github.com/NVIDIA/open-gpu-kernel-modules/archive/{version}.tar.gz", "--unpack"),
        "settingsHash": prefetch(f"https://github.com/NVIDIA/nvidia-settings/archive/{version}.tar.gz", "--unpack"),
    }


def main() -> None:
    with open(SOURCES_PATH) as file:
        sources: dict[str, Any] = json.load(file)

    tags: set[str] = fetch_tags(KERNEL_IMAGE) & fetch_tags(NVIDIA_IMAGE)
    tag: str = max(filter(TAG_PATTERN.fullmatch, tags), key=parse_version_numbers)

    kernel_manifest: dict[str, Any] = fetch_manifest(KERNEL_IMAGE, tag=tag)
    nvidia_manifest: dict[str, Any] = fetch_manifest(NVIDIA_IMAGE, tag=tag)

    sources["kernel"] = {"version": parse_kernel_version(tag), "layerDigest": parse_layer_digest(kernel_manifest)}
    sources["nvidiaModules"] = {"layerDigest": parse_layer_digest(nvidia_manifest)}

    nvidia_version: str = parse_nvidia_version(fetch_labels(NVIDIA_IMAGE, manifest=nvidia_manifest))

    if nvidia_version != sources["nvidia"]["version"]:
        sources["nvidia"] = fetch_nvidia_source(nvidia_version)

    with open(SOURCES_PATH, "w") as file:
        json.dump(sources, file, indent=2)
        file.write("\n")


if __name__ == "__main__":
    main()
