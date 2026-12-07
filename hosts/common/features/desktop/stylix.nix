{
  # keep-sorted start
  config,
  inputs,
  pkgs,
  # keep-sorted end
  ...
}: {
  imports = [inputs.stylix.nixosModules.stylix];

  stylix = {
    enable = true;

    polarity = "dark";
    base16Scheme = "${pkgs.base16-schemes}/share/themes/catppuccin-macchiato.yaml";

    cursor = {
      package = pkgs.catppuccin-cursors.macchiatoBlue;
      name = "catppuccin-macchiato-blue-cursors";
      size = 24;
    };

    # the home-manager target already puts the theme in the users' data dir
    # this one patches it into gtksourceview itself and rebuilds everything that links it, inkscape included
    targets.gtksourceview.enable = false;
  };

  home-manager.sharedModules = [{stylix.targets.qt.enable = false;}]; # the system qt target already themes qt for every user; the home-manager one supports only qtct

  # the `qt` module sets these for shells only; user services that start before plasma, like `gpg-agent` with its pinentry, get them through pam
  environment.sessionVariables = {
    QT_QPA_PLATFORMTHEME = config.qt.platformTheme;
    QT_STYLE_OVERRIDE = config.qt.style;
  };
}
