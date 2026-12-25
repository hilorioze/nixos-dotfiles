_final: prev: {
  unstablePkgs = prev.unstablePkgs.extend (_unstableFinal: unstablePrev: {
    nix-update = unstablePrev.nix-update.overrideAttrs (oldAttrs: {
      patches =
        (oldAttrs.patches or [])
        ++ [./skip-package-environment.patch];
    });
  });
}
