{
  # keep-sorted start
  config,
  lib',
  lib,
  outputs,
  pkgs,
  # keep-sorted end
  ...
}: let
  gatewayHost = "claude-code-gateway.${config.networking.domain}";
in {
  sops = {
    secrets = {
      "services/cliproxyapi/management-key".restartUnits = ["claude-code-gateway.service"];

      "services/claude-code-gateway/tokens/claude-remote-control-proxy/hashed-token".restartUnits = ["claude-code-gateway.service"];
    };

    templates."services/claude-code-gateway/users.json" = {
      content = builtins.toJSON {
        # keep-sorted start
        alex = config.sops.placeholder."services/cliproxyapi/users/alex/inference-key";
        danil = config.sops.placeholder."services/cliproxyapi/users/danil/inference-key";
        hilorioze = config.sops.placeholder."services/cliproxyapi/users/hilorioze/inference-key";
        # keep-sorted end
      };

      restartUnits = ["claude-code-gateway.service"];
    };
  };

  services.traefik.dynamicConfigOptions.http = {
    middlewares.tailnet-only.ipAllowList.sourceRange = with outputs.nixosConfigurations.hel0.config.services.headscale.settings.prefixes; [v4 v6];

    routers = {
      # claude signs in only to a gateway on a private address; keep strangers off the status line, which answers without a login, and from starting a sign-in to send its link to a user
      claude-code-gateway = {
        entryPoints = ["https"];
        rule = "Host(`${gatewayHost}`) && !PathRegexp(`^/v[0-9]+/management`)"; # cliproxyapi takes relayed management calls as local ones

        middlewares = ["tailnet-only"];

        service = "claude-code-gateway";
      };

      # browsers with their own dns may resolve the gateway to its public address
      claude-code-gateway-sign-in = {
        entryPoints = ["https"];
        rule = "Host(`${gatewayHost}`) && Method(`GET`) && (Path(`/device`) || Path(`/device/callback`))";

        service = "claude-code-gateway";
      };
    };

    services.claude-code-gateway.loadBalancer.servers = [{url = "http://${config.systemd.services.claude-code-gateway.environment.CLAUDE_CODE_GATEWAY_HOST}:${config.systemd.services.claude-code-gateway.environment.CLAUDE_CODE_GATEWAY_PORT}";}];
  };

  systemd.services.claude-code-gateway = lib.mkMerge [
    lib'.systemd.hardening

    {
      wantedBy = ["multi-user.target"];

      after = ["cliproxyapi.service"];

      environment = {
        CLAUDE_CODE_GATEWAY_HOST = "127.0.0.1";
        CLAUDE_CODE_GATEWAY_PORT = "8318";

        CLAUDE_CODE_GATEWAY_URL = "https://${gatewayHost}";

        CLAUDE_CODE_GATEWAY_OIDC_ISSUER = "https://idm.${config.networking.domain}/application/o/claude-code-gateway/";
        CLAUDE_CODE_GATEWAY_OIDC_CLIENT_ID = "claude-code-gateway";

        CLAUDE_CODE_GATEWAY_COMPACTION = builtins.toJSON {
          "codex/gpt-6.3-astra" = {
            model = "codex/gpt-6.1-sol";
            effort = "medium";
          };
        };

        # business seats spend fast at the standard rate through 2026
        CLAUDE_CODE_GATEWAY_FAST_UNTIL = builtins.toJSON {
          "codex/gpt-6.3-astra" = "2027-01-01T00:00:00Z";
        };

        inherit (config.systemd.services.cliproxyapi-warmup.environment) CLIPROXYAPI_CODEX_HEADERS CLIPROXYAPI_URL;

        CLIPROXYAPI_QUOTAS_URL = with config.systemd.services.cliproxyapi-quotas.environment; "http://${CLIPROXYAPI_QUOTAS_HOST}:${CLIPROXYAPI_QUOTAS_PORT}";
      };

      serviceConfig = {
        DynamicUser = true;

        StateDirectory = "claude-code-gateway";

        LoadCredential = [
          "management-key:${config.sops.secrets."services/cliproxyapi/management-key".path}"

          "users.json:${config.sops.templates."services/claude-code-gateway/users.json".path}"

          "claude-remote-control-proxy-hashed-token:${config.sops.secrets."services/claude-code-gateway/tokens/claude-remote-control-proxy/hashed-token".path}"
        ];

        ExecStart = lib.getExe pkgs.claude-code-gateway;

        Restart = "always";
        RestartSec = 2;
      };
    }
  ];
}
