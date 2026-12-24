{lib, ...}: {
  services.kdeconnect.enable = true;

  # hide the package's own autostart; it races the unit for the daemon and isn't ordered after plasmashell
  xdg.configFile."autostart/org.kde.kdeconnect.daemon.desktop".text = ''
    [Desktop Entry]
    Hidden=true
  '';

  systemd.user.services.kdeconnect.Unit = {
    After = lib.mkForce ["plasma-ksmserver.service"]; # start once wayland is up, like plasmashell; not `graphical-session.target`: it comes after plasmashell and would make a cycle
    Before = ["plasma-plasmashell.service"]; # stop after plasmashell: on logout its kdeconnect widget reactivates a stopped daemon and blocks until plasmashell gets killed

    ConditionEnvironment = "WAYLAND_DISPLAY"; # a switch after logout can start it, and it crashes without a display
  };
}
