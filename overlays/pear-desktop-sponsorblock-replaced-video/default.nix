_final: prev: {
  pear-desktop = prev.pear-desktop.overrideAttrs (oldAttrs: {
    patches =
      (oldAttrs.patches or [])
      ++ [./replaced-video.patch];
  });
}
