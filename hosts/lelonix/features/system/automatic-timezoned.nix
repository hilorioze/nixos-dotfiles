{lib, ...}: {
  services = {
    automatic-timezoned.enable = true;

    geoclue2.enableWifi = false; # prevent latency spikes from a scan every 5 minutes; location by ip is enough for the timezone
  };

  environment.etc."geoclue/geoclue.conf".text = lib.generators.toINI {} {ip.method = "ichnaea";}; # geoclue turns location by ip off without a method, and its module doesn't set one
}
