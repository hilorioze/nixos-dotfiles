_final: prev: {
  kdePackages = prev.kdePackages.overrideScope (_kdeFinal: kdePrev: {
    kwin = kdePrev.kwin.overrideAttrs (oldAttrs: {
      patches =
        (oldAttrs.patches or [])
        ++ [./wake-screens-after-sleep.patch];
    });
  });
}
