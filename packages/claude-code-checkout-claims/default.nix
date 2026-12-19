{
  # keep-sorted start
  atomic-file,
  git,
  lib,
  writers,
  # keep-sorted end
}:
(writers.writePython3Bin "claude-code-checkout-claims" {
  libraries = [atomic-file];

  makeWrapperArgs = ["--prefix PATH : ${lib.makeBinPath [git]}"];

  doCheck = false; # treefmt already lints the script with ruff
} (builtins.readFile ./claude-code-checkout-claims.py)).overrideAttrs (oldAttrs: {
  passthru.skipUpdate = true; # the script lives in this repository

  meta = oldAttrs.meta // {platforms = ["x86_64-linux"];};
})
