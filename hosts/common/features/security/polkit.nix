{
  # keep-sorted start
  config,
  lib,
  # keep-sorted end
  ...
}: {
  systemd.services = lib.mkIf config.security.polkit.enable {
    polkit.stopIfChanged = false; # restart it in place; by default a switch keeps it stopped until the end, and `fwupd-refresh.service` fails without it
  };
}
