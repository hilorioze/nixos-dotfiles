{
  # keep-sorted start
  config,
  lib,
  outputs,
  pkgs,
  # keep-sorted end
  ...
}: let
  gatewayHost = "claude-code-gateway.${config.networking.fqdn}";
in {
  sops = {
    secrets = {
      "services/cliproxyapi/management-key".restartUnits = ["claude-code-gateway.service"];

      "services/cliproxyapi/users/claude-code-gateway/inference-key".restartUnits = ["claude-code-gateway.service"];
    };

    templates."services/claude-code-gateway/users.json" = {
      content = builtins.toJSON {
        # keep-sorted start
        danil = config.sops.placeholder."services/cliproxyapi/users/danil/inference-key";
        hilorioze = config.sops.placeholder."services/cliproxyapi/users/claude-code-gateway/inference-key";
        # keep-sorted end
      };

      restartUnits = ["claude-code-gateway.service"];
    };
  };

  services.traefik.dynamicConfigOptions.http = {
    middlewares.tailnet-only.ipAllowList.sourceRange = with outputs.nixosConfigurations.hel0.config.services.headscale.settings.prefixes; [v4 v6];

    routers = {
      claude-code-gateway = {
        entryPoints = ["https"];
        rule = "Host(`${gatewayHost}`) && !PathRegexp(`^/v[0-9]+/management`) && !PathPrefix(`/oauth/`)"; # cliproxyapi takes relayed management calls as local ones; `/oauth/` is the login router's

        service = "claude-code-gateway";
      };

      # the sign-in approves codes without asking; keep strangers from starting a sign-in and sending its link to a user
      claude-code-gateway-login = {
        entryPoints = ["https"];
        rule = "Host(`${gatewayHost}`) && PathPrefix(`/oauth/`)";

        middlewares = ["tailnet-only"];

        service = "claude-code-gateway";
      };
    };

    services.claude-code-gateway.loadBalancer.servers = [{url = "http://${config.systemd.services.claude-code-gateway.environment.CLAUDE_CODE_GATEWAY_HOST}:${config.systemd.services.claude-code-gateway.environment.CLAUDE_CODE_GATEWAY_PORT}";}];
  };

  systemd.services.claude-code-gateway = {
    wantedBy = ["multi-user.target"];

    after = ["cliproxyapi.service"];

    environment = {
      CLAUDE_CODE_GATEWAY_HOST = "127.0.0.1";
      CLAUDE_CODE_GATEWAY_PORT = "8318";

      CLAUDE_CODE_GATEWAY_URL = "https://${gatewayHost}";

      CLAUDE_CODE_GATEWAY_OIDC_ISSUER = "https://idm.${config.networking.domain}/application/o/claude-code-gateway/";
      CLAUDE_CODE_GATEWAY_OIDC_CLIENT_ID = "claude-code-gateway";

      inherit (config.systemd.services.cliproxyapi-warmup.environment) CLIPROXYAPI_CODEX_HEADERS CLIPROXYAPI_URL;
    };

    serviceConfig = {
      DynamicUser = true;

      StateDirectory = "claude-code-gateway";

      LoadCredential = [
        "management-key:${config.sops.secrets."services/cliproxyapi/management-key".path}"

        # keep-sorted start
        "inference-key:${config.sops.secrets."services/cliproxyapi/users/claude-code-gateway/inference-key".path}"
        "users.json:${config.sops.templates."services/claude-code-gateway/users.json".path}"
        # keep-sorted end
      ];

      ExecStart = lib.getExe pkgs.claude-code-gateway;

      Restart = "always";
      RestartSec = 2;
    };
  };
}
