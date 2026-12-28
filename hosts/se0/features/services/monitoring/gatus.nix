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
      routers.gatus = {
        entryPoints = ["http" "https"];
        rule = "Host(`status.${config.networking.domain}`)";

        service = "gatus";
      };

      services.gatus.loadBalancer.servers = [{url = "http://127.0.0.1:${toString config.services.gatus.settings.web.port}";}];
    };

    postgresql = {
      authRules = ["local gatus gatus peer"];

      ensureDatabases = ["gatus"];

      ensureUsers = [
        {
          name = "gatus";

          ensureDBOwnership = true;
        }
      ];
    };

    gatus = {
      enable = true;

      settings = {
        metrics = true; # `/metrics` endpoint for prometheus

        storage = let
          retentionDays = 30;

          checkIntervalSeconds = 60; # default gatus interval
        in {
          type = "postgres";

          # lib/pq uses `/tmp` by default; force the postgresql service socket dir
          path = "postgresql:///gatus?host=/run/${config.systemd.services.postgresql.serviceConfig.RuntimeDirectory}";

          # per endpoint
          maximum-number-of-results = retentionDays * 24 * 3600 / checkIntervalSeconds;
          maximum-number-of-events = retentionDays * 10;
        };

        ui.default-sort-by = "group"; # name, group, health (https://github.com/TwiN/gatus/blob/fba833f64b7e91b4c06deeefe009f8597e793feb/config/ui/ui.go#L50)

        endpoints = let
          # keep-sorted start
          cexNixosConfig = outputs.nixosConfigurations.cex-nixos.config;
          de0Config = outputs.nixosConfigurations.de0.config;
          fakesynologyNixosConfig = outputs.nixosConfigurations.fakesynology-nixos.config;
          hel0Config = outputs.nixosConfigurations.hel0.config;
          se0Config = outputs.nixosConfigurations.se0.config;
          # keep-sorted end

          se0Host = se0Config.networking.fqdn;

          prometheusBaseUrl = "http://${se0Host}:${toString se0Config.services.prometheus.port}";

          headscaleBaseUrl = se0Config.services.headscale.settings.server_url;

          lampacBaseUrl = "https://lampac.${config.networking.domain}";

          mailserverHost = hel0Config.mailserver.fqdn;

          mkAgentboxZoneEndpoints = name: zone: [
            {
              name = "${name}-dns";
              group = "agentboxes";

              url = se0Config.virtualisation.agentbox.bridge.address; # knot doesn't listen on the tailnet

              dns = {
                query-name = zone;
                query-type = "NS";
              };

              conditions = [
                "[DNS_RCODE] == NOERROR"

                "[BODY] == ${se0Host}."
              ];
            }

            {
              name = "${name}-dnssec";
              group = "agentboxes";

              url = "1.1.1.1"; # a validating resolver answers SERVFAIL once the zone's signatures or its DS in the parent stop matching

              dns = {
                query-name = zone;
                query-type = "NS";
              };

              conditions = [
                "[DNS_RCODE] == NOERROR"

                "[BODY] == ${se0Host}."
              ];
            }
          ];

          mkResticEndpoint = nixosConfig: {
            name = "restic-${nixosConfig.networking.hostName}";
            group = "platform";

            url = "https://restic.${nixosConfig.networking.fqdn}";

            conditions = ["[STATUS] == 401"]; # it has no page open without a login
          };

          mkNixCacheEndpoint = nixosConfig: {
            name = "nix-cache-${nixosConfig.networking.hostName}";
            group = "platform";

            url = "https://${nixosConfig.networking.fqdn}/nix-cache-info";
            headers.Host = "nix-cache.${nixosConfig.networking.domain}";

            conditions = ["[STATUS] == 200"];
          };

          mkCookieBrowserEndpoint = nixosConfig: {
            name = "cookie-browser-${nixosConfig.networking.hostName}";
            group = "services";

            url = "https://cookie-browser.${nixosConfig.networking.fqdn}/health"; # traefik serves novnc's viewer here without authentik

            conditions = [
              "[STATUS] == 200"

              "[BODY] == pat(*noVNC*)"
            ];
          };

          mkCookiesEndpoint = nixosConfig: {
            name = "cookies-${nixosConfig.networking.hostName}";
            group = "services";

            url = "https://cookies.${nixosConfig.networking.fqdn}/health"; # reads the browser's cookies without giving them out

            conditions = ["[STATUS] == 200"];
          };

          mkHilotEndpoint = service: {
            name = service;
            group = "services";

            url = "https://${service}.${se0Host}/healthz";

            conditions = [
              "[STATUS] == 200"

              "[BODY].status == ok"
            ];
          };

          mkLanDnsEndpoint = nixosConfig: {
            name = "coredns-${nixosConfig.networking.hostName}";
            group = "platform";

            url = nixosConfig.networking.fqdn;

            # the host resolves its own name without asking the other lan hosts
            dns = {
              query-name = nixosConfig.networking.fqdn;
              query-type = "A";
            };

            conditions = [
              "[DNS_RCODE] == NOERROR"

              "[BODY] != \"\""
            ];
          };

          mkNodeExporterEndpoint = nixosConfig: {
            name = "node-exporter-${nixosConfig.networking.hostName}";
            group = "telemetry";

            url = "http://${nixosConfig.networking.fqdn}:${toString nixosConfig.services.prometheus.exporters.node.port}/";

            conditions = ["[STATUS] == 200"];
          };

          mkSnmpExporterEndpoint = hostName: {
            name = "snmp-exporter-${hostName}";
            group = "telemetry";

            url = "http://${hostName}.${config.networking.domain}:9116/snmp?target=127.0.0.1&module=synology&auth=public_v2";

            conditions = [
              "[STATUS] == 200"

              "[BODY] == pat(*snmp_scrape_duration_seconds*)"
            ];
          };

          mkTraefikDashboardEndpoint = nixosConfig: {
            name = "traefik-dashboard-${nixosConfig.networking.hostName}";
            group = "platform";

            url = "https://traefik.${nixosConfig.networking.fqdn}/";

            client.ignore-redirect = true; # the redirect to the authentik login proves both traefik and the authentik session check answer

            conditions = ["[STATUS] == 302"];
          };
        in
          [
            # keep-sorted start block=yes newline_separated=yes case=no by_regex=(?:name\s*=\s*"|\(mk)([^"\s]+)
            {
              name = "alertmanager";
              group = "observability";

              url = "http://${se0Host}:${toString se0Config.services.prometheus.alertmanager.port}/-/ready"; # `/-/healthy` only proves the process is up

              conditions = ["[STATUS] == 200"];
            }

            {
              name = "authentik";
              group = "platform";

              url = "https://idm.${config.networking.domain}/-/health/ready/";

              conditions = ["[STATUS] == 200"];
            }

            {
              name = "authentik-ldap";
              group = "platform";

              url = "tls://${se0Host}:6636";

              conditions = ["[CONNECTED] == true"];
            }

            {
              name = "carcass";
              group = "services";

              url = "https://carcass.${config.networking.domain}/healthz";

              conditions = [
                "[STATUS] == 200"

                "[BODY].status == ok"
              ];
            }

            {
              name = "claude-code-gateway";
              group = "services";

              url = "https://claude-code-gateway.${config.networking.domain}/healthz"; # relayed to cliproxyapi, so both have to answer

              conditions = [
                "[STATUS] == 200"

                "[BODY].status == ok"
              ];
            }

            {
              name = "cliproxyapi";
              group = "services";

              url = "https://cliproxyapi.${config.networking.domain}/healthz";

              conditions = [
                "[STATUS] == 200"

                "[BODY].status == ok"
              ];
            }

            {
              name = "codex-radar";
              group = "services";

              url = "https://codex-radar.${config.networking.domain}/healthz";

              conditions = [
                "[STATUS] == 200"

                "[BODY].status == ok"
              ];
            }

            (mkCookieBrowserEndpoint cexNixosConfig)

            (mkCookieBrowserEndpoint fakesynologyNixosConfig)

            (mkCookiesEndpoint cexNixosConfig)

            (mkCookiesEndpoint fakesynologyNixosConfig)

            {
              name = "deadlocked-relay-egress";
              group = "services";

              url = "https://deadlocked-relay.${fakesynologyNixosConfig.networking.fqdn}/client";

              headers = {
                Connection = "Upgrade";
                Upgrade = "websocket";

                Sec-WebSocket-Key = "AAAAAAAAAAAAAAAAAAAAAA=="; # rfc 6455 format: 16-byte nonce encoded as rfc 4648 base64
                Sec-WebSocket-Version = "13";
              };

              conditions = ["[STATUS] == 101"];
            }

            {
              name = "deadlocked-relay-ingest";
              group = "services";

              url = "tcp://${fakesynologyNixosConfig.networking.fqdn}:6346";
              body = "$DEADLOCKED_RELAY_HEALTH_BODY";

              conditions = [
                "[CONNECTED] == true"

                "[BODY] == 0000000000000000"
              ];
            }

            {
              name = "garage";
              group = "platform";

              url = "https://s3.${config.networking.domain}";

              conditions = ["[STATUS] == 403"]; # it refuses requests without a key
            }

            {
              name = "gatus";
              group = "platform";

              url = "https://status.${config.networking.domain}/health";

              conditions = ["[STATUS] == 200"];
            }

            {
              name = "grafana";
              group = "observability";

              url = "${se0Config.services.grafana.settings.server.root_url}/api/health";

              conditions = [
                "[STATUS] == 200"

                "[BODY].database == ok"
              ];
            }

            {
              name = "headscale";
              group = "platform";

              url = "${headscaleBaseUrl}/health";

              conditions = [
                "[STATUS] == 200"

                "[BODY].status == pass"
              ];
            }

            {
              name = "hilot-browser";
              group = "services";

              url = "https://hilot-browser.${config.networking.domain}/health"; # traefik serves novnc's viewer here without authentik

              conditions = [
                "[STATUS] == 200"

                "[BODY] == pat(*noVNC*)"
              ];
            }

            (mkHilotEndpoint "hilot-bot-hilorioze")

            (mkHilotEndpoint "hilot-bot-qpw")

            (mkHilotEndpoint "hilot-detector")

            (mkHilotEndpoint "hilot-downloader")

            (mkHilotEndpoint "hilot-transcoder")

            (mkHilotEndpoint "hilot-transcriber")

            {
              name = "lampac";
              group = "services";

              url = "${lampacBaseUrl}/api/myip"; # simplest health check endpoint

              conditions = ["[STATUS] == 200"];
            }

            {
              name = "lampac-torrserver";
              group = "services";

              url = "${lampacBaseUrl}/ts/echo";

              conditions = ["[STATUS] == 200"];
            }

            (mkLanDnsEndpoint cexNixosConfig)

            (mkLanDnsEndpoint fakesynologyNixosConfig)

            {
              name = "loki";
              group = "observability";

              url = "https://loki.${config.networking.domain}/ready";

              conditions = ["[STATUS] == 200"];
            }

            {
              name = "mailserver-imaps";
              group = "platform";

              url = "tls://${mailserverHost}:${toString hel0Config.services.dovecot2.settings."service imap-login"."inet_listener imaps".port}";
              body = "A001 CAPABILITY\r\n";

              conditions = [
                "[CONNECTED] == true"

                "[BODY] == pat(* OK *IMAP4rev1*)"
              ];
            }

            {
              name = "mailserver-managesieve";
              group = "platform";

              url = "tls://${mailserverHost}:${toString hel0Config.mailserver.listeners.manageSieve.port}";
              body = "NOOP\r\n";

              conditions = [
                "[CONNECTED] == true"

                "[BODY] == pat(*\"IMPLEMENTATION\" *\"SIEVE\" *\"VERSION\" \"1.0\"*OK*)"
              ];
            }

            {
              name = "mailserver-mta-sts";
              group = "platform";

              url = "https://mta-sts.${config.networking.domain}/.well-known/mta-sts.txt";

              conditions = ["[STATUS] == 200"];
            }

            {
              name = "mailserver-submissions";
              group = "platform";

              url = "tls://${mailserverHost}:465";
              body = "QUIT\r\n";

              conditions = [
                "[CONNECTED] == true"

                "[BODY] == pat(220 ${mailserverHost} ESMTP*)"
              ];
            }

            {
              name = "mud";
              group = "services";

              url = "tcp://mud.${config.networking.domain}:4000";
              body = "\r\n"; # gatus reads a reply only after sending a body

              conditions = [
                "[CONNECTED] == true"

                "[BODY] == pat(Welcome!*)"
              ];
            }

            {
              name = "niks3";
              group = "platform";

              url = "https://niks3.${config.networking.domain}/health";

              conditions = ["[STATUS] == 200"];
            }

            {
              name = "nix-cache";
              group = "platform";

              url = "https://nix-cache.${config.networking.domain}/nix-cache-info";

              conditions = ["[STATUS] == 200"];
            }

            # cloudflare in front of `nix-cache` hides a host that is down
            (mkNixCacheEndpoint de0Config)

            (mkNixCacheEndpoint se0Config)

            (mkNodeExporterEndpoint cexNixosConfig)

            (mkNodeExporterEndpoint de0Config)

            (mkNodeExporterEndpoint fakesynologyNixosConfig)

            (mkNodeExporterEndpoint hel0Config)

            (mkNodeExporterEndpoint se0Config)

            {
              name = "podman-exporter-se0";
              group = "telemetry";

              url = "http://${se0Host}:${toString se0Config.services.prometheus.exporters.podman.port}/";

              conditions = ["[STATUS] == 200"];
            }

            {
              name = "prometheus";
              group = "observability";

              url = "${prometheusBaseUrl}/-/ready"; # `/-/healthy` only proves the process is up

              conditions = ["[STATUS] == 200"];
            }

            (mkResticEndpoint cexNixosConfig)

            (mkResticEndpoint fakesynologyNixosConfig)

            (mkSnmpExporterEndpoint "cex")

            (mkSnmpExporterEndpoint "fakesynology")

            {
              name = "speedtest-cex-nixos";
              group = "services";

              url = "https://speedtest.${cexNixosConfig.networking.fqdn}/backend/empty";

              conditions = ["[STATUS] == 200"];
            }

            {
              name = "syncthing-se0";
              group = "platform";

              url = "http://${se0Host}:8384/rest/noauth/health";

              conditions = [
                "[STATUS] == 200"

                "[BODY].status == OK"
              ];
            }

            {
              name = "tailnet-derp-se0";
              group = "platform";

              url = "${headscaleBaseUrl}/derp/probe";

              conditions = ["[STATUS] == 200"];
            }

            # the server answers a path without a token with a json error
            {
              name = "telegram-bot-api";
              group = "services";

              url = "https://telegram-bot-api.${config.networking.domain}/";

              conditions = [
                "[STATUS] == 404"

                "[BODY].ok == false"
              ];
            }

            # a missing file of the bot in the url hermes builds, with the colon percent-encoded: the files server answers it with its html page, a path traefik refuses gets traefik's plain text
            {
              name = "telegram-bot-api-files";
              group = "services";

              url = "https://telegram-bot-api.${config.networking.domain}/file/bot8658908506%3Ax/var/lib/telegram-bot-api/8658908506:x/documents/none";

              conditions = [
                "[STATUS] == 404"

                "[BODY] == pat(*<h1>404 Not Found</h1>*)"
              ];
            }

            (mkTraefikDashboardEndpoint cexNixosConfig)

            (mkTraefikDashboardEndpoint de0Config)

            (mkTraefikDashboardEndpoint fakesynologyNixosConfig)

            (mkTraefikDashboardEndpoint hel0Config)

            (mkTraefikDashboardEndpoint se0Config)
            # keep-sorted end
          ]
          ++ map (name: {
            inherit name;
            group = "services";

            url = "https://${name}.${config.networking.domain}/health";

            conditions = [
              "[STATUS] == 200"

              "[BODY].status == ok"
            ];
          }) (lib.filter (lib.hasPrefix "twitch-drops-miner-") (lib.attrNames se0Config.virtualisation.oci-containers.containers))
          ++ mkAgentboxZoneEndpoints "agentbox" se0Config.virtualisation.agentbox.domain
          ++ lib.concatLists (lib.mapAttrsToList (name: _machine: let
              zone = "${name}.${se0Config.virtualisation.agentbox.domain}";
            in
              mkAgentboxZoneEndpoints "agentbox-${name}" zone
              ++ [
                {
                  name = "agentbox-${name}-https";
                  group = "agentboxes";

                  url = "https://traefik.${zone}/ping"; # through se0's traefik, which passes it through to the agentbox's

                  conditions = [
                    "[STATUS] == 200"

                    "[CERTIFICATE_EXPIRATION] > 168h" # the agentbox renews its own certificate through knot
                  ];
                }

                {
                  name = "agentbox-${name}-browser";
                  group = "services";

                  url = "https://browser.${zone}/health"; # the agentbox's traefik serves novnc's viewer here without authentik

                  conditions = [
                    "[STATUS] == 200"

                    "[BODY] == pat(*noVNC*)"
                  ];
                }
              ])
            se0Config.virtualisation.agentbox.machines);
      };
    };
  };

  systemd.services.gatus = {
    after = [
      # keep-sorted start
      "postgresql.target"
      "prometheus.service"
      # keep-sorted end
    ];

    requires = ["postgresql.target"];

    # the probe sends a raw binary protocol payload
    # normal yaml strings cannot represent arbitrary bytes such as NUL directly
    # gatus expands this environment variable before parsing yaml; yaml.v3 decodes `!!binary` to raw bytes
    environment.DEADLOCKED_RELAY_HEALTH_BODY = "!!binary AAAAAjAwMDAwMDAwMDAwMDAwMDA="; # b"\x00\x00\x00\x020000000000000000"
  };
}
