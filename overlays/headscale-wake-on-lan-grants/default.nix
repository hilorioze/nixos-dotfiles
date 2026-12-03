_final: prev: {
  headscale = prev.headscale.overrideAttrs (oldAttrs: {
    patches =
      (oldAttrs.patches or [])
      ++ [./wake-on-lan-grants.patch];
  });
}
