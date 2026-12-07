{
  # keep-sorted start
  config,
  lib,
  # keep-sorted end
  ...
}: {
  sops.secrets."services/alertmanager/telegram-bot-token" = {
    owner = config.systemd.services.alertmanager.serviceConfig.User;

    restartUnits = ["alertmanager.service"];
  };

  users = {
    users.alertmanager = {
      isSystemUser = true;

      group = config.users.groups.alertmanager.name;
    };

    groups.alertmanager = {};
  };

  services.prometheus = {
    alertmanagers = [
      {
        static_configs = [
          {
            targets = ["localhost:${toString config.services.prometheus.alertmanager.port}"]; # prometheus and alertmanager share this host; once they don't, use alertmanager's fqdn and open its port in the headscale acl
          }
        ];
      }
    ];

    alertmanager = {
      enable = true;

      configuration = {
        route = {
          receiver = "telegram";

          group_by = ["alertname" "instance"];

          routes = [
            {
              matchers = ["kind = event"];

              receiver = "telegram-events";

              group_by = ["..."]; # one message per event

              group_wait = "0s";
            }
          ];
        };

        receivers = let
          telegram = {
            bot_token_file = config.sops.secrets."services/alertmanager/telegram-bot-token".path;

            chat_id = 5421773461;
          };
        in [
          {
            name = "telegram";

            telegram_configs = [
              (telegram
                // {
                  # one line per alert; the default template lists every label, and a couple dozen alerts overflow telegram's 4096 characters
                  message = ''
                    {{ if .Alerts.Firing }}Firing:
                    {{ range .Alerts.Firing }}{{ .Annotations.summary }}
                    {{ end }}{{ end }}{{ if .Alerts.Resolved }}Resolved:
                    {{ range .Alerts.Resolved }}{{ .Annotations.summary }}
                    {{ end }}{{ end }}'';
                })
            ];
          }

          {
            name = "telegram-events";

            telegram_configs = [
              (telegram
                // {
                  message = "{{ range .Alerts }}{{ .Annotations.summary }}{{ end }}";

                  send_resolved = false; # an event has nothing to resolve
                })
            ];
          }
        ];
      };
    };
  };

  systemd.services.alertmanager.serviceConfig = {
    DynamicUser = lib.mkForce false;

    User = config.users.users.alertmanager.name;
  };
}
