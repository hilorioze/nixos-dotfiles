{
  # keep-sorted start
  config,
  lib,
  outputs,
  # keep-sorted end
  ...
}: {
  services = {
    traefik.dynamicConfigOptions.http = {
      routers.homepage-dashboard = {
        entryPoints = ["http" "https"];
        rule = "Host(`dashboard.${config.networking.domain}`)";

        service = "homepage-dashboard";
      };

      services.homepage-dashboard.loadBalancer.servers = [{url = "http://127.0.0.1:${toString config.services.homepage-dashboard.listenPort}";}];
    };

    homepage-dashboard = {
      enable = true;

      allowedHosts = "dashboard.${config.networking.domain}";

      services = let
        mkService = name: icon: href: {
          ${name} = {
            inherit href icon;
          };
        };

        mkTraefikDashboardService = nixosConfiguration: let
          inherit (nixosConfiguration.config.networking) fqdn hostName;
        in
          mkService "Traefik (${hostName})" "traefik.svg" "https://traefik.${fqdn}";
      in [
        {
          Infrastructure =
            [
              # keep-sorted start block=yes newline_separated=yes case=no by_regex=mkService\s+"([^"]+)
              (mkService "Authentik" "authentik.svg" "https://idm.${config.networking.domain}")

              (mkService "Gatus" "gatus.svg" "https://status.${config.networking.domain}")

              (mkService "Grafana" "grafana.svg" outputs.nixosConfigurations.se0.config.services.grafana.settings.server.root_url)

              (mkService "Synology DSM" "synology.svg" "https://fakesynology.${config.networking.domain}")
              # keep-sorted end
            ]
            ++ lib.mapAttrsToList (_: mkTraefikDashboardService) (lib.filterAttrs (_: host: host.config.services.traefik.enable) outputs.nixosConfigurations);
        }

        {
          Services = [
            # keep-sorted start block=yes newline_separated=yes case=no by_regex=mkService\s+"([^"]+)
            (mkService "ArchiSteamFarm" "archisteamfarm.png" "https://archisteamfarm.${config.networking.domain}")

            (mkService "Carcass" "mdi-cube-outline" "https://carcass.${config.networking.domain}")

            (mkService "Codex Radar" "mdi-radar" "https://codex-radar.${config.networking.domain}")

            (mkService "Twitch Drops Miner (caligula)" "twitch.svg" "https://twitch-drops-miner-caligula.${config.networking.domain}")

            (mkService "Twitch Drops Miner (hilorioze)" "twitch.svg" "https://twitch-drops-miner-hilorioze.${config.networking.domain}")

            (mkService "Twitch Drops Miner (zikkk)" "twitch.svg" "https://twitch-drops-miner-zikkk.${config.networking.domain}")
            # keep-sorted end
          ];
        }
      ];

      settings = {
        title = "hilorioze";

        layout = [
          {
            Infrastructure = {
              style = "row";

              columns = 3;
            };
          }

          {
            Services = {
              style = "row";

              columns = 3;
            };
          }
        ];
      };

      widgets = [
        {
          search.provider = "duckduckgo";
        }
      ];
    };
  };
}
