{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  home = {
    packages = [pkgs.vicelauncher];

    activation.writeViceLauncherSettings = let
      settings = (pkgs.formats.json {}).generate "vicelauncher-settings.json" {
        protonVersion = pkgs.proton-ge-bin.steamcompattool; # the launcher doesn't see steam's `extraCompatPackages`

        gameFolder = "/var/lib/games/GTA6";
        workspaceRoot = "/var/lib/games/ViceLauncher";
      };
    in
      lib.hm.dag.entryAfter ["writeBoundary"] ''
        config_file=${lib.escapeShellArg "${config.xdg.dataHome}/ViceLauncher/settings.json"}
        settings_file=${settings}

        if [[ -s $config_file ]]; then
          run ${pkgs.runtimeShell} -c '${lib.getExe pkgs.jq} --slurp ".[0] * .[1]" $1 $2 | ${lib.getExe' pkgs.moreutils "sponge"} $1' -- $config_file $settings_file
        else
          run ${lib.getExe' pkgs.coreutils "install"} -D --mode=644 $settings_file $config_file
        fi
      '';
  };
}
