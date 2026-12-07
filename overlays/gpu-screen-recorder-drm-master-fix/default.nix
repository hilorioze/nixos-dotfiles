_final: prev: {
  gpu-screen-recorder = prev.gpu-screen-recorder.overrideAttrs (oldAttrs: {
    patches =
      (oldAttrs.patches or [])
      ++ [./drm-master-fix.patch];
  });
}
