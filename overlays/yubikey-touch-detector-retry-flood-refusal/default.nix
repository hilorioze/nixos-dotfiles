_final: prev: {
  yubikey-touch-detector = prev.yubikey-touch-detector.overrideAttrs (oldAttrs: {
    # plasma refuses a notification identical to the previous one within a second, which drops the touch prompt of a decryption right after another; retry once that second has passed
    patches =
      (oldAttrs.patches or [])
      ++ [./retry-flood-refusal.patch];
  });
}
