_final: prev: {
  unstablePkgs = prev.unstablePkgs.extend (_unstableFinal: unstablePrev: {
    nix-update = unstablePrev.nix-update.overrideAttrs (previousAttrs: {
      patches =
        (previousAttrs.patches or [])
        ++ [./skip-package-environment.patch];
    });
  });
}
