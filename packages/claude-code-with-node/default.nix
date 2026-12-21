{
  # keep-sorted start
  lib,
  makeWrapper,
  nodejs,
  symlinkJoin,
  unstablePkgs,
  # keep-sorted end
}: let
  claude-code = let
    minimumVersion = "2.1.354"; # first release with opus and sonnet 5.6
  in
    if lib.versionOlder unstablePkgs.claude-code.version minimumVersion
    then
      unstablePkgs.claude-code.override {
        manifest = {
          version = minimumVersion;

          platforms.linux-x64 = {
            binary = "claude.zst";

            checksum = "0c55b4b22dc71e21a9083c3850a413c9659d820ef7fd56dd3faaacd463317b3b";
          };
        };
      }
    else unstablePkgs.claude-code;
in
  symlinkJoin {
    name = "claude-code-with-node";

    inherit (claude-code) version;

    paths = [claude-code];

    nativeBuildInputs = [makeWrapper];

    postBuild = ''
      wrapProgram $out/bin/${claude-code.meta.mainProgram} \
        --prefix PATH : ${lib.makeBinPath [nodejs]}
    '';

    passthru.skipUpdate = true; # version follows the `nixpkgs-unstable` input

    meta = claude-code.meta // {platforms = ["x86_64-linux"];};
  }
