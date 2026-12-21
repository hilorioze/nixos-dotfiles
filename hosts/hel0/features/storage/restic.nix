{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  imports = [../../../common/features/storage/restic/restic.nix];

  services = {
    postgresqlBackup = {
      enable = true;

      databases = ["hilot"];
    };

    restic.backups.system = let
      headscaleBackupPath = "/var/lib/headscale/backup.sqlite";
    in {
      paths = [
        # keep-sorted start
        "/var/lib/mail-state"
        "/var/lib/private/garage"
        config.mailserver.storage.path
        config.services.postgresqlBackup.location
        headscaleBackupPath
        # keep-sorted end
      ];

      # copying the live database file can catch it in the middle of a write
      backupPrepareCommand = ''${lib.getExe pkgs.sqlite} ${config.services.headscale.settings.database.sqlite.path} ".backup ${headscaleBackupPath}"'';
    };
  };
}
