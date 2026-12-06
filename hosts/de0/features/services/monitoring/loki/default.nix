{
  # keep-sorted start
  config,
  pkgs,
  # keep-sorted end
  ...
}: {
  services.loki = {
    enable = true;

    configuration = {
      auth_enabled = false;

      server.http_listen_port = 3100; # the default, set for its clients to read

      common = {
        path_prefix = config.services.loki.dataDir;

        replication_factor = 1;

        ring = {
          # bypass interface auto-detection; avoids occasional "no useable address found" errors
          # (required by internal clustering logic, but completely irrelevant in our case)
          instance_addr = "127.0.0.1";

          kvstore.store = "inmemory";
        };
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
}
