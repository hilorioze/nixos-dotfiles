final: prev: {
  unstablePkgs = prev.unstablePkgs.extend (_unstableFinal: unstablePrev: {
    # from 8.1.24 on cliproxyapi turns `input_audio` parts into the `audio_url` codex accepts, so audio reaches codex models
    cliproxyapi = unstablePrev.cliproxyapi.overrideAttrs (finalAttrs: oldAttrs: let
      version = "8.1.29";
    in
      final.lib.throwIf (final.lib.versionAtLeast oldAttrs.version version) "cliproxyapi ${oldAttrs.version} is in nixpkgs, drop this overlay" {
        inherit version;

        src = final.fetchFromGitHub {
          owner = "router-for-me";
          repo = "CLIProxyAPI";

          tag = "v${finalAttrs.version}";
          hash = "sha256-xWyhX5Od1/qkM36uaU7jVvtKqoRexmeocRM/dX0vQF8=";
        };

        vendorHash = "sha256-WUbMD30d1CU1KWFey8dIG0K/lO4TCObiuDJowITRwk8=";
      });
  });
}
