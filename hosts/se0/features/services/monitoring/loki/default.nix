{
  # keep-sorted start
  config,
  lib,
  outputs,
  pkgs,
  # keep-sorted end
  ...
}: {
  sops = let
    hostNames = lib.attrNames (lib.filterAttrs (_: nixosConfig: nixosConfig.config.services.fluent-bit.enable) outputs.nixosConfigurations);
  in {
    secrets = lib.genAttrs (map (hostName: "services/loki/users/${hostName}/hashed-password") hostNames) (_: {}); # traefik hashes every push: bcrypt at the lowest cost (`htpasswd -nBC 4`), enough for random passwords

    templates."services/traefik/loki.htpasswd" = {
      content = lib.concatMapStringsSep "\n" (hostName: "${hostName}:${config.sops.placeholder."services/loki/users/${hostName}/hashed-password"}") hostNames;

      owner = config.users.users.traefik.name;

      restartUnits = ["traefik.service"]; # traefik reads the file only when it loads the middleware
    };
  };

  services = {
    restic.snapshot.exclude = [config.services.loki.dataDir];

    traefik.dynamicConfigOptions.http = {
      middlewares.loki-basic-auth.basicAuth.usersFile = config.sops.templates."services/traefik/loki.htpasswd".path;

      routers = {
        loki-push = {
          entryPoints = ["https"];
          rule = "Host(`loki.${config.networking.domain}`) && Path(`/loki/api/v1/push`)";

          middlewares = ["loki-basic-auth"];

          observability.accessLogs = false; # hosts ship the access log here too, so every push would log the next one

          service = "loki";
        };

        # gatus checks readiness without a password
        loki-ready = {
          entryPoints = ["https"];
          rule = "Host(`loki.${config.networking.domain}`) && Path(`/ready`)";

          service = "loki";
        };
      };

      services.loki.loadBalancer.servers = [{url = "http://${config.services.loki.configuration.server.http_listen_address}:${toString config.services.loki.configuration.server.http_listen_port}";}];
    };

    loki = {
      enable = true;

      configuration = {
        auth_enabled = false;

        # loki checks no passwords; other hosts push through traefik
        server = {
          http_listen_address = "127.0.0.1";
          http_listen_port = 3100; # the default, set for its clients to read

          grpc_listen_address = "127.0.0.1";
        };

        common = {
          path_prefix = config.services.loki.dataDir;

          replication_factor = 1;

          instance_addr = "127.0.0.1"; # loki's components reach each other here instead of an interface address, which grpc doesn't listen on

          ring.kvstore.store = "inmemory";
        };

        schema_config.configs = [
          {
            from = "2026-04-01";

            store = "tsdb";
            object_store = "filesystem";
            schema = "v13";

            index = {
              prefix = "index_";
              period = "24h";
            };
          }
        ];

        limits_config.shard_streams.time_sharding_enabled = true; # after an outage hosts send their buffers out of order; a stream drops everything over an hour older than its newest line

        ruler = {
          alertmanager_url = "http://localhost:${toString config.services.prometheus.alertmanager.port}"; # loki and alertmanager share this host; once they don't, use alertmanager's fqdn and open its port in the headscale acl

          storage = {
            type = "local";

            local.directory = pkgs.linkFarm "loki-rules" [
              {
                name = "fake/rules.yaml"; # `fake` is the tenant of a loki without auth

                path = ./rules.yaml;
              }
            ];
          };
        };
      };
    };
  };
}
