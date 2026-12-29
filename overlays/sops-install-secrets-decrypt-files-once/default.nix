sops-nix: final: _prev: {
  sops-install-secrets = (final.callPackage sops-nix {}).sops-install-secrets.overrideAttrs (oldAttrs: {
    # every secret decrypts its whole file again, 0.2s each with a tpm key; backport the fix from https://github.com/Mic92/sops-nix/pull/1007
    patches =
      (oldAttrs.patches or [])
      ++ [
        (final.fetchpatch {
          url = "https://github.com/Mic92/sops-nix/commit/85a6614c04f535ad1aa58650bee37939e125c4d1.patch";

          hash = "sha256-3z28fdhqSKnDa9bpvWbyK8+4ilAIu74nYqyNlNyyx4c=";
        })
      ];
  });
}
