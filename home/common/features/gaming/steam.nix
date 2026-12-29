{inputs, ...}: {
  imports = [inputs.steam-config-nix.homeModules.default];

  programs.steam.config = {
    enable = true;

    defaultCompatTool = "GE-Proton";
  };

  systemd.user.tmpfiles.rules = [
    "L %h/.local/share/Steam/steamapps - - - - /var/lib/games/SteamLibrary/steamapps" # share one library between users, runtimes and proton included

    "d %h/.local/share/Steam/compatdata" # mounted over the shared `compatdata` while steam runs, so every user has their own prefixes
  ];
}
