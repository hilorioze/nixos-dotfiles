_final: prev: {
  unstablePkgs = prev.unstablePkgs.extend (_unstableFinal: unstablePrev: {
    headscale = unstablePrev.headscale.overrideAttrs (oldAttrs: {
      patches =
        (oldAttrs.patches or [])
        ++ [./wake-on-lan-grants.patch];
    });
  });
}
