{
  # keep-sorted start
  config,
  lib,
  outputs,
  pkgs,
  # keep-sorted end
  ...
}: {
  home = {
    packages = [pkgs.claude-code-with-node];

    # not `programs.claude-code.settings`: `/model` saves the pick into this file, which home-manager would link read-only
    activation.writeClaudeCodeSettings = let
      settings = pkgs.writeText "claude-code-settings.json" (builtins.toJSON {
        forceLoginMethod = "gateway";
        forceLoginGatewayUrl = "https://claude-code-gateway.${outputs.nixosConfigurations.se0.config.networking.domain}";
      });
    in
      lib.hm.dag.entryAfter ["linkGeneration"] ''
        settings_file=${lib.escapeShellArg "${config.home.homeDirectory}/.claude/settings.json"}

        if [[ -s $settings_file ]]; then
          run ${pkgs.runtimeShell} -c '${lib.getExe pkgs.jq} --slurp ".[0] * .[1]" $1 $2 | ${lib.getExe' pkgs.moreutils "sponge"} $1' -- $settings_file ${settings}
        else
          run ${lib.getExe' pkgs.coreutils "install"} -D --mode=600 ${settings} $settings_file
        fi
      '';
  };
}
