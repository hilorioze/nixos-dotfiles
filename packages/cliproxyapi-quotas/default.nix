{
  # keep-sorted start
  cliproxyapi-accounts,
  cliproxyapi-format,
  python3Packages,
  writers,
  # keep-sorted end
}:
(writers.writePython3Bin "cliproxyapi-quotas" {
  libraries = [
    # keep-sorted start
    cliproxyapi-accounts
    cliproxyapi-format
    python3Packages.aiohttp
    # keep-sorted end
  ];

  doCheck = false; # treefmt already lints the script with ruff
} (builtins.readFile ./cliproxyapi-quotas.py)).overrideAttrs (oldAttrs: {
  passthru.skipUpdate = true; # the script lives in this repository

  meta =
    oldAttrs.meta
    // {
      platforms = ["aarch64-linux"];
    };
})
