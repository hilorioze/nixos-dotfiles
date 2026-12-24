{
  # keep-sorted start
  atomic-file,
  claude-account-profile,
  claude-code-rate-limits,
  claude-code-status,
  cliproxyapi-format,
  writers,
  # keep-sorted end
}:
(writers.writePython3Bin "claude-code-status-line" {
  libraries = [
    # keep-sorted start
    atomic-file
    claude-account-profile
    claude-code-rate-limits
    claude-code-status
    cliproxyapi-format
    # keep-sorted end
  ];

  doCheck = false; # treefmt already lints the script with ruff
} (builtins.readFile ./claude-code-status-line.py)).overrideAttrs (oldAttrs: {
  passthru.skipUpdate = true; # the script lives in this repository

  meta = oldAttrs.meta // {platforms = ["x86_64-linux"];};
})
