{pkgs, ...}: {
  services.syncthing.tray = {
    enable = true;

    package = pkgs.syncthingtray; # `syncthingtray-minimal` is way too minimal
  };

  systemd.user.services.syncthingtray.Unit.ConditionEnvironment = "WAYLAND_DISPLAY"; # a switch after logout can start it, and it crashes without a display
}
