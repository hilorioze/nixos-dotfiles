{lib, ...}: {
  services.fail2ban = {
    enable = true;

    jails.DEFAULT.settings.backend = lib.mkForce "systemd[rotated=on]"; # the default `rotated=off` reads only the journal files found at start, so after the first rotation the jails stop seeing new log lines
  };
}
