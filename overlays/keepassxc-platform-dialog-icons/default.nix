_final: prev: {
  keepassxc = prev.keepassxc.overrideAttrs (oldAttrs: {
    patches =
      (oldAttrs.patches or [])
      ++ [./platform-dialog-icons.patch];
  });
}
