{
  # keep-sorted start
  atomic-file,
  claude-code-rate-limits,
  writers,
  # keep-sorted end
}:
(writers.writePython3Bin "claude-code-quota-wrap-up" {
  libraries = [
    # keep-sorted start
    atomic-file
    claude-code-rate-limits
    # keep-sorted end
  ];

  doCheck = false; # treefmt already lints the script with ruff
} (builtins.readFile ./claude-code-quota-wrap-up.py)).overrideAttrs (oldAttrs: {
  passthru.skipUpdate = true; # the script lives in this repository

  meta = oldAttrs.meta // {platforms = ["x86_64-linux"];};
})
