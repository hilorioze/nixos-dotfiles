{
  # keep-sorted start
  appimageTools,
  fetchurl,
  lib,
  nix-update-script,
  # keep-sorted end
}: let
  pname = "quickshare";

  version = "0.6";

  src = fetchurl {
    url = "https://github.com/kidfromjupiter/nearby/releases/download/v${version}/QuickShare-x86_64.AppImage";

    hash = "sha256-jIF/XsyhQwILexUvSyuGEplu9/IxRJCumAcgGzOUbFs=";
  };

  contents = appimageTools.extract {
    inherit pname;

    inherit version;

    inherit src;
  };
in
  appimageTools.wrapType2 {
    inherit pname;

    inherit version;

    inherit src;

    extraPkgs = pkgs:
      with pkgs; [
        # keep-sorted start
        bluez
        curl
        zstd
        # keep-sorted end
      ];

    extraInstallCommands = ''
      cp --recursive ${contents}/usr/share $out/
    '';

    # upstream pushes a version tag before the release that carries the appimage, such as `v0.7`; follow published releases
    passthru.updateScript.command = nix-update-script {
      extraArgs = ["--use-github-releases"];
    };

    meta = {
      description = "Implementation of Google's Nearby Connections, Nearby Presence, Fast Pair and QuickShare";
      homepage = "https://github.com/kidfromjupiter/nearby";

      license = lib.licenses.asl20;

      mainProgram = "quickshare";

      platforms = ["x86_64-linux"];
    };
  }
