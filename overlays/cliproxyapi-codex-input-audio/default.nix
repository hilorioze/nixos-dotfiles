final: prev: {
  unstablePkgs = prev.unstablePkgs.extend (_unstableFinal: unstablePrev: {
    # from 8.1.24 on cliproxyapi turns `input_audio` parts into the `audio_url` codex accepts, so audio reaches codex models
    cliproxyapi = unstablePrev.cliproxyapi.overrideAttrs (finalAttrs: oldAttrs: let
      version = "8.1.32";
    in
      final.lib.throwIf (final.lib.versionAtLeast oldAttrs.version version) "cliproxyapi ${oldAttrs.version} is in nixpkgs, drop this overlay" {
        inherit version;

        src = final.fetchFromGitHub {
          owner = "router-for-me";
          repo = "CLIProxyAPI";

          tag = "v${finalAttrs.version}";
          hash = "sha256-KCVSZbHo7H6nFN/9H/Zmtxz3MkNwEvABeA3QoDubkz8=";
        };

        vendorHash = "sha256-0Z+YLc70yYGHhsEqqLoHCsZe5n9lIFLiRQ+yzejqDfg=";
      });
  });
}
