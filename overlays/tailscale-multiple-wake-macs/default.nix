_final: prev: {
  tailscale = prev.tailscale.overrideAttrs (oldAttrs: {
    patches =
      (oldAttrs.patches or [])
      ++ [./multiple-wake-macs.patch];
  });
}
