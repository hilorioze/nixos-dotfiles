{
  # keep-sorted start
  config,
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
        job_name = "hilot";

        static_configs = [
          {
            targets = [
              # keep-sorted start
              "localhost:9101"
              "localhost:9102"
              "localhost:9103"
              "localhost:9104"
              "localhost:9105"
              "localhost:9106"
              # keep-sorted end
            ];
          }
        ];
      }

      {
        job_name = "node-exporter";

        static_configs = let
          mkNodeTarget = nixosConfiguration: "${nixosConfiguration.config.networking.fqdn}:${toString nixosConfiguration.config.services.prometheus.exporters.node.port}";
        in [
          {
            targets = with outputs.nixosConfigurations; [
              # keep-sorted start
              (mkNodeTarget cex-nixos)
              (mkNodeTarget de0)
              (mkNodeTarget fakesynology-nixos)
              (mkNodeTarget hel0)
              (mkNodeTarget se0)
              # keep-sorted end
            ];
          }
        ];
      }

      {
        job_name = "podman-exporter";

        static_configs = [
          {
            targets = ["${outputs.nixosConfigurations.se0.config.networking.fqdn}:${toString outputs.nixosConfigurations.se0.config.services.prometheus.exporters.podman.port}"];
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
