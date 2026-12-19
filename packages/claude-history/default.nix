{
  # keep-sorted start
  python3Packages,
  writers,
  # keep-sorted end
}:
(writers.writePython3Bin "claude-history" {
  libraries = [python3Packages.markdown-it-py];

  doCheck = false; # treefmt already lints the script with ruff
} (builtins.readFile ./claude-history.py)).overrideAttrs (oldAttrs: {
  passthru.skipUpdate = true; # the script lives in this repository

  meta = oldAttrs.meta // {platforms = ["x86_64-linux"];};
})
