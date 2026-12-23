{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  sops = {
    secrets = {
      # keep-sorted start
      "credentials/restic/encryption-password" = {};
      "credentials/restic/password" = {};
      # keep-sorted end
    };

    templates."services/restic/credentials.env".content = ''
      RESTIC_REST_USERNAME=${config.networking.hostName}
      RESTIC_REST_PASSWORD=${config.sops.placeholder."credentials/restic/password"}
    '';
  };

  services.restic = {
    snapshot.exclude = [
      # keep-sorted start
      "/home/*/.cache"
      "/home/*/.local/share/containers/storage/overlay*"
      "/root/.cache"
      "/var/cache"
      "/var/lib/containers/storage/overlay*"
      "/var/log"
      # keep-sorted end
    ];

    # each server at home gets a copy of its own, so damage to one doesn't reach the other
    backups = lib.genAttrs (lib.remove config.networking.hostName ["cex-nixos" "fakesynology-nixos"]) (serverName: let
      snapshotPath = "/.restic-snapshot-${serverName}";

      btrfs = lib.getExe' pkgs.btrfs-progs "btrfs";
    in {
      repository = "rest:https://restic.${serverName}.${config.networking.domain}/${config.networking.hostName}/";
      initialize = true;

      environmentFile = config.sops.templates."services/restic/credentials.env".path;

      passwordFile = config.sops.secrets."credentials/restic/encryption-password".path;

      paths = map (path: "${snapshotPath}${path}") config.services.restic.snapshot.paths;
      exclude = map (path: "${snapshotPath}${path}") config.services.restic.snapshot.exclude;

      extraBackupArgs = ["--retry-lock=1h"]; # the server prunes the repository under an exclusive lock

      # a snapshot freezes running databases at one moment, and they recover from it as after a power cut
      backupPrepareCommand = ''
        # left behind when the host goes down during a backup
        if [[ -e ${snapshotPath} ]]; then
          ${btrfs} subvolume delete ${snapshotPath}
        fi

        ${btrfs} subvolume snapshot -r / ${snapshotPath}
      '';

      backupCleanupCommand = "${btrfs} subvolume delete ${snapshotPath}";

      inhibitsSleep = true;

      timerConfig = {
        OnCalendar = "12,18:00"; # no `Persistent`: it runs a missed backup right after boot, even at night
        RandomizedDelaySec = "1h";
      };
    });
  };
}
