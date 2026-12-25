{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: let
  # days a host may go without a new snapshot; the desktops are off for days
  maxSnapshotAges = removeAttrs {
    # keep-sorted start
    cex-nixos = 2;
    de0 = 2;
    fakesynology-nixos = 2;
    hel0 = 2;
    hilonix = 14;
    lelonix = 14;
    se0 = 2;
    # keep-sorted end
  } [config.networking.hostName];

  backedUpHosts = lib.attrNames maxSnapshotAges;
in {
  sops = {
    secrets = lib.mkMerge (map (hostName: {
        "services/restic/users/${hostName}/hashed-password" = {};

        "services/restic/users/${hostName}/encryption-password".owner = config.users.users.restic.name;
      })
      backedUpHosts);

    templates."services/restic/htpasswd" = {
      content = lib.concatMapStrings (hostName: "${hostName}:${config.sops.placeholder."services/restic/users/${hostName}/hashed-password"}\n") backedUpHosts;

      owner = config.users.users.restic.name;

      restartUnits = ["restic-rest-server.service"];
    };
  };

  services = {
    traefik.dynamicConfigOptions.http = {
      routers.restic = {
        entryPoints = ["https"];
        rule = "Host(`restic.${config.networking.fqdn}`)";

        service = "restic";
      };

      services.restic.loadBalancer.servers = [{url = "http://${config.services.restic.server.listenAddress}";}];
    };

    restic = {
      server = {
        enable = true;

        listenAddress = "127.0.0.1:8000";

        htpasswd-file = config.sops.templates."services/restic/htpasswd".path;
        privateRepos = true;

        appendOnly = true; # a compromised host can't delete its older backups
      };

      snapshot.exclude = [config.services.restic.server.dataDir]; # the backups of the other hosts

      # the hosts can't prune their append-only repositories themselves
      backups = lib.listToAttrs (map (hostName:
          lib.nameValuePair "prune-${hostName}" {
            user = config.users.users.restic.name;

            repository = "${config.services.restic.server.dataDir}/${hostName}";

            passwordFile = config.sops.secrets."services/restic/users/${hostName}/encryption-password".path;

            pruneOpts = [
              "--retry-lock=1h"

              "--keep-daily=7"
              "--keep-weekly=4"
              "--keep-monthly=6"
            ];

            checkOpts = ["--read-data-subset=5%"];

            timerConfig = {
              OnCalendar = "Mon 15:00"; # between the backups, as pruning locks the repository
              RandomizedDelaySec = "1h";
            };
          })
        backedUpHosts);
    };

    prometheus.exporters.node.extraFlags = ["--collector.textfile.directory=/run/${config.systemd.services.restic-snapshot-metrics.serviceConfig.RuntimeDirectory}"];
  };

  # a backup that never starts leaves no failed unit; the age of the newest snapshot shows it
  systemd.services.restic-snapshot-metrics = {
    startAt = "hourly";

    wantedBy = ["multi-user.target"];

    serviceConfig = {
      Type = "oneshot";

      User = config.users.users.restic.name;

      RuntimeDirectory = "restic-snapshot-metrics";
      RuntimeDirectoryPreserve = true; # a oneshot loses its runtime directory when it exits; keep the metrics for node-exporter

      ExecStart = lib.escapeShellArgs [
        (pkgs.writers.writePython3 "restic-snapshot-metrics" {
          doCheck = false; # treefmt already lints the script with ruff
        } (builtins.readFile ./snapshot-metrics.py))
        config.services.restic.server.dataDir
        (pkgs.writers.writeJSON "restic-max-snapshot-ages.json" maxSnapshotAges)
      ];
    };
  };
}
