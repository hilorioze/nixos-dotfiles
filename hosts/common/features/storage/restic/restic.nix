{
  # keep-sorted start
  config,
  lib,
  outputs,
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

    # each server gets a copy of its own, so damage to one doesn't reach the others
    backups = lib.mapAttrs (serverName: _: let
      snapshotPath = "/.restic-snapshot-${serverName}";

      btrfs = lib.getExe' pkgs.btrfs-progs "btrfs";

      deleteSnapshot = ''
        if [[ -e ${snapshotPath} ]]; then
          ${btrfs} subvolume delete ${snapshotPath}
        fi
      '';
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
        ${deleteSnapshot}
        ${btrfs} subvolume snapshot -r / ${snapshotPath}
      '';

      backupCleanupCommand = deleteSnapshot; # also runs after a skipped backup, which has no snapshot

      timerConfig = {
        OnCalendar = "12,18:00";
        RandomizedDelaySec = "1h";
      };
    }) (lib.filterAttrs (_: host: host.config.services.restic.server.enable) (removeAttrs outputs.nixosConfigurations [config.networking.hostName]));
  };

  systemd = {
    # a top-level slice; a cpu weight only counts against siblings, and applications run in `user.slice`
    slices.restic.sliceConfig.CPUWeight = "idle";

    services =
      lib.mapAttrs' (backupName: _:
        lib.nameValuePair "restic-backups-${backupName}" {
          serviceConfig = {
            Slice = "restic.slice";

            # a run missed in sleep starts right after wake-up; skip it at night
            ExecCondition = pkgs.writeShellScript "restic-daytime" ''
              hour=$(date +%-H)
              ((hour >= 9 && hour < 22))
            '';
          };
        })
      config.services.restic.backups;
  };
}
