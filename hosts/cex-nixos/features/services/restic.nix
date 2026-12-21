{
  # keep-sorted start
  config,
  lib,
  # keep-sorted end
  ...
}: let
  backedUpHosts = [
    # keep-sorted start
    "hel0"
    "se0"
    # keep-sorted end
  ];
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
        rule = "Host(`restic.${config.networking.domain}`)";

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

      # the hosts can't prune their append-only repositories themselves
      backups = lib.genAttrs backedUpHosts (hostName: {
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
          OnCalendar = "weekly";
          RandomizedDelaySec = "1h";

          Persistent = true;
        };
      });
    };
  };
}
