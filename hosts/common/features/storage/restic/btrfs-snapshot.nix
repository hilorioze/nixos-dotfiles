{
  # keep-sorted start
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  imports = [./restic.nix];

  # a snapshot freezes running databases at one moment, and they recover from it as after a power cut
  services.restic.backups.system = let
    snapshotPath = "/.restic-snapshot";

    btrfs = lib.getExe' pkgs.btrfs-progs "btrfs";
  in {
    paths = [snapshotPath];

    exclude = map (path: "${snapshotPath}${path}") [
      # keep-sorted start
      "/home/*/.cache"
      "/home/*/.local/share/containers/storage/overlay*"
      "/root/.cache"
      "/var/cache"
      "/var/lib/containers/storage/overlay*"
      "/var/lib/loki"
      "/var/log"
      # keep-sorted end
    ];

    backupPrepareCommand = ''
      # left behind when the host goes down during a backup
      if [[ -e ${snapshotPath} ]]; then
        ${btrfs} subvolume delete ${snapshotPath}
      fi

      ${btrfs} subvolume snapshot -r / ${snapshotPath}
    '';

    backupCleanupCommand = "${btrfs} subvolume delete ${snapshotPath}";
  };
}
