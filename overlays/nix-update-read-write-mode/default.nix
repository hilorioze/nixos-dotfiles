_final: prev: {
  unstablePkgs = prev.unstablePkgs.extend (_unstableFinal: unstablePrev: {
    nix-update = unstablePrev.nix-update.overrideAttrs (oldAttrs: {
      postPatch =
        (oldAttrs.postPatch or "")
        + ''
          substituteInPlace nix_update/eval.py \
            --replace-fail '"--eval",' '"--eval", "--read-write-mode",'
        '';
    });
  });
}
