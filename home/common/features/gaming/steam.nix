{inputs, ...}: {
  imports = [inputs.steam-config-nix.homeModules.default];

  programs.steam.config = {
    enable = true;

    defaultCompatTool = "GE-Proton";
  };
}
