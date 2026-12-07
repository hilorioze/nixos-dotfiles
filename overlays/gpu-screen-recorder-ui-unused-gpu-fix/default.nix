_final: prev: {
  gpu-screen-recorder-ui = prev.gpu-screen-recorder-ui.overrideAttrs (oldAttrs: {
    patches =
      (oldAttrs.patches or [])
      ++ [./unused-gpu-fix.patch];
  });
}
