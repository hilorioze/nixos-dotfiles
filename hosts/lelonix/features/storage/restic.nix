{lib, ...}: {
  # declared again, the option adds these settings to every backup
  options.services.restic.backups = lib.mkOption {
    type = with lib.types;
      attrsOf (submodule {
        extraBackupArgs = ["--limit-upload=2048"]; # in KiB/s; full-speed uploads over wi-fi add 20ms to the ping
      });
  };
}
