{
  # keep-sorted start
  config,
  lib,
  outputs,
  # keep-sorted end
  ...
}: {
  services.prometheus = {
    enable = true;

    extraFlags = ["--enable-feature=created-timestamp-zero-ingestion"]; # a labelled counter's series appears with its first increment; a zero sample at its start timestamp lets `increase` see that increment

    ruleFiles = [./rules.yaml];

    scrapeConfigs = [
      # keep-sorted start block=yes newline_separated=yes
      {
        job_name = "gatus";

        static_configs = [
          {
            targets = ["localhost:${toString config.services.gatus.settings.web.port}"];
          }
        ];
      }

      {
        job_name = "node-exporter";

        static_configs = [
          {
            targets = lib.mapAttrsToList (_: host: "${host.config.networking.fqdn}:${toString host.config.services.prometheus.exporters.node.port}") (lib.filterAttrs (_: host: host.config.services.prometheus.exporters.node.enable) outputs.nixosConfigurations);
          }
        ];
      }

      {
        job_name = "podman-exporter";

        static_configs = [
          {
            targets = lib.mapAttrsToList (_: host: "${host.config.networking.fqdn}:${toString host.config.services.prometheus.exporters.podman.port}") (lib.filterAttrs (_: host: host.config.services.prometheus.exporters.podman.enable) outputs.nixosConfigurations);
          }
        ];
      }

      {
        job_name = "synology-snmp";

        metrics_path = "/snmp";

        params = {
          auth = ["public_v2"];
          module = ["synology"];
        };

        static_configs = [
          # keep-sorted start block=yes newline_separated=yes
          {
            targets = ["cex.hilorioze.com:9116"];
            labels.instance = "cex";
          }

          {
            targets = ["fakesynology.hilorioze.com:9116"];
            labels.instance = "fakesynology";
          }
          # keep-sorted end
        ];

        relabel_configs = [
          {
            target_label = "__param_target";
            replacement = "127.0.0.1";
          }
        ];
      }
      # keep-sorted end
    ];
  };

  systemd.services.prometheus.after = ["prometheus-podman-exporter.service"];
}
