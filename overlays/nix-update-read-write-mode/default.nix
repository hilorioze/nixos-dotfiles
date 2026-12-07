_final: prev: {
  unstablePkgs = prev.unstablePkgs.extend (_unstableFinal: unstablePrev: {
    nix-update = unstablePrev.nix-update.overrideAttrs (previousAttrs: {
      postPatch =
        (previousAttrs.postPatch or "")
        + ''
          substituteInPlace nix_update/eval.py \
            --replace-fail '"--eval",' '"--eval", "--read-write-mode",'
        '';
    });
  });
}
