{
  # keep-sorted start
  atomic-file,
  claude-code-status,
  cliproxyapi-accounts,
  cliproxyapi-format,
  python3Packages,
  writers,
  # keep-sorted end
}:
(writers.writePython3Bin "claude-code-gateway" {
  libraries = [
    # keep-sorted start
    atomic-file
    claude-code-status
    cliproxyapi-accounts
    cliproxyapi-format
    python3Packages.aiohttp
    # keep-sorted end
  ];

  doCheck = false; # treefmt lints the script with ruff
} (builtins.readFile ./claude-code-gateway.py)).overrideAttrs (oldAttrs: {
  passthru.skipUpdate = true; # the script lives in this repository

  meta =
    oldAttrs.meta
    // {
      platforms = ["aarch64-linux"];
    };
})
