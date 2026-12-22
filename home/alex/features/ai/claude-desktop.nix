{
  # keep-sorted start
  outputs,
  pkgs,
  # keep-sorted end
  ...
}: {
  home.packages = [pkgs.claude-desktop];

  # the app's own "third-party" configurations; sign in to the gateway instead of claude.ai
  xdg.configFile = let
    configurationId = "5b0c6a4e-7f0a-4c55-9d0e-3c1f6f2f8a41";
  in {
    "Claude-3p/configLibrary/_meta.json".text = builtins.toJSON {
      appliedId = configurationId;

      entries = [
        {
          id = configurationId;

          name = "claude-code-gateway";
        }
      ];
    };

    "Claude-3p/configLibrary/${configurationId}.json".text = builtins.toJSON {
      bootstrapUrl = "https://claude-code-gateway.${outputs.nixosConfigurations.se0.config.networking.domain}/user/bootstrap";
    };
  };
}
