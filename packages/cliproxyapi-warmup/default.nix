{
  # keep-sorted start
  atomic-file,
  cliproxyapi-accounts,
  python3Packages,
  writers,
  # keep-sorted end
}:
(writers.writePython3Bin "cliproxyapi-warmup" {
  libraries = [
    # keep-sorted start
    atomic-file
    cliproxyapi-accounts
    python3Packages.aiohttp
    # keep-sorted end
  ];

  doCheck = false; # treefmt already lints the script with ruff
} (builtins.readFile ./cliproxyapi-warmup.py)).overrideAttrs (oldAttrs: {
  passthru.skipUpdate = true; # the script lives in this repository

  meta =
    oldAttrs.meta
    // {
      platforms = ["aarch64-linux"];
    };
})
