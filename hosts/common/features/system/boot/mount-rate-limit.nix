let
  managerEnvironment.SYSTEMD_DEFAULT_MOUNT_RATE_LIMIT_BURST = "100"; # after 5 mount events in a second systemd puts off further mounts until the next one, and startup waits for them
in {
  boot.initrd.systemd = {inherit managerEnvironment;};

  systemd = {inherit managerEnvironment;};
}
