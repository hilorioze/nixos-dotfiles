final: prev: {
  age-plugin-tpm = prev.age-plugin-tpm.overrideAttrs (oldAttrs: {
    # age 1.4 writes `p256tagv2` stanzas; backport support from https://github.com/Foxboron/age-plugin-tpm/pull/52
    patches =
      (oldAttrs.patches or [])
      ++ [
        (final.fetchpatch {
          url = "https://github.com/Foxboron/age-plugin-tpm/commit/d2dba4cc6fc57888c645abe81d27bc53b56df8b9.patch";

          hash = "sha256-7RfEpLqVgoFZlPpEDpD/LnaMfbYDY3kltquo9B2TCH4=";
        })
      ];

    vendorHash = "sha256-3mowMNt8brgxyxagoDRZpO2CFlyG2FbyPhTXnWBbWmU=";

    meta = oldAttrs.meta // {broken = false;};
  });
}
