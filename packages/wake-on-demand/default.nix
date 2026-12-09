{
  # keep-sorted start
  tailnet-wake,
  writers,
  # keep-sorted end
}:
(writers.writePython3Bin "wake-on-demand" {
  libraries = [tailnet-wake];

  doCheck = false; # treefmt lints the script with ruff
} (builtins.readFile ./wake-on-demand.py)).overrideAttrs (oldAttrs: {
  passthru.skipUpdate = true; # the script lives in this repository

  meta =
    oldAttrs.meta
    // {
      platforms = [
        # keep-sorted start
        "aarch64-linux"
        "x86_64-linux"
        # keep-sorted end
      ];
    };
})
