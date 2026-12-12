{
  imports = [../../../common/features/terminal/konsole.nix];

  programs.konsole = {
    profiles.default.extraConfig = {
      General = {
        TerminalColumns = 201;
        TerminalRows = 52;

        StartInCurrentSessionDir = false; # keep cwd inheritance out of new tabs
      };

      Interaction.AllowEscapedLinks = true; # open links hidden behind text (osc 8) on ctrl+click
    };

    extraConfig.KonsoleWindow.UseSingleInstance = true; # let tabs move between windows
  };
}
