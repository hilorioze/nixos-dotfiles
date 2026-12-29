{
  # keep-sorted start
  config,
  lib,
  utils,
  # keep-sorted end
  ...
}: {
  systemd.services =
    lib.mapAttrs' (_: user:
      lib.nameValuePair "home-manager-${utils.escapeSystemdPath user.home.username}" {
        before = lib.mkForce []; # don't hold the login screen until the activation is over; the files of the previous boot are still in place
      })
    config.home-manager.users;
}
