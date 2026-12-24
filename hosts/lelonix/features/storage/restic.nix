{lib, ...}: {
  services.restic.backups = lib.genAttrs ["cex-nixos" "fakesynology-nixos"] (_: {
    extraBackupArgs = ["--limit-upload=2048"]; # in KiB/s; full-speed uploads over wi-fi add 20ms to the ping
  });
}
