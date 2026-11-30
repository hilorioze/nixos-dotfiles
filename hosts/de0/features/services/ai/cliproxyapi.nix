{
  # keep-sorted start
  config,
  inputs,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  imports = ["${inputs.nixpkgs-unstable}/nixos/modules/services/misc/cliproxyapi.nix"]; # not in 26.05

  documentation.nixos.enable = false; # the module's manual chapter has redirect ids that 26.05 doesn't know

  sops.secrets = let
    cliproxyapiSecret.restartUnits = ["cliproxyapi.service"];
  in
    {
      "services/cliproxyapi/management-key".restartUnits = [
        # keep-sorted start
        "cliproxyapi-cooldown-reset.service"
        "cliproxyapi-warmup.service"
        "cliproxyapi.service"
        # keep-sorted end
      ];

      "services/cliproxyapi/low-priority-accounts/claude/zikkk" = {};

      "services/cliproxyapi/api-keys/opencode-go" = cliproxyapiSecret;

      # keep-sorted start
      "services/cliproxyapi/users/claude-code-gateway/inference-key" = cliproxyapiSecret;
      "services/cliproxyapi/users/danil/inference-key" = cliproxyapiSecret;
      # keep-sorted end
    }
    // lib.mapAttrs' (name: _machine: lib.nameValuePair "services/cliproxyapi/users/hermes-${name}/inference-key" cliproxyapiSecret) config.virtualisation.agentbox.machines;

  sops.templates."services/cliproxyapi/low-priority-accounts.json" = {
    content = builtins.toJSON {
      # in spending order, from priority `0` down, below dynamically ranked accounts
      claude = [config.sops.placeholder."services/cliproxyapi/low-priority-accounts/claude/zikkk"];

      codex = [
        "valerykiracofercykk@googlemail.com"
        "montonoraadelle.sia@gmail.com"
      ];
    };

    restartUnits = ["cliproxyapi-warmup.service"];
  };

  services = {
    traefik.dynamicConfigOptions.http = {
      routers.cliproxyapi = {
        entryPoints = ["https"];
        rule = "Host(`cliproxyapi.${config.networking.fqdn}`) && (PathPrefix(`/v1/`) || Path(`/healthz`))"; # keep management and oauth callbacks private

        service = "cliproxyapi";
      };

      services.cliproxyapi.loadBalancer.servers = [{url = "http://127.0.0.1:${toString config.services.cliproxyapi.settings.server.port}";}];
    };

    cliproxyapi = {
      enable = true;

      package = pkgs.unstablePkgs.cliproxyapi;

      settings = {
        server = {
          host = "0.0.0.0"; # the firewall keeps the port off the internet; tailscale accepts tailnet traffic before it gets there

          commercial-mode = true; # with `request-log` off, failed requests still get written to disk with their prompts
        };

        access.api-keys =
          [
            # keep-sorted start
            {_secret = config.sops.secrets."services/cliproxyapi/users/claude-code-gateway/inference-key".path;}
            {_secret = config.sops.secrets."services/cliproxyapi/users/danil/inference-key".path;}
            # keep-sorted end
          ]
          ++ lib.mapAttrsToList (name: _machine: {_secret = config.sops.secrets."services/cliproxyapi/users/hermes-${name}/inference-key".path;}) config.virtualisation.agentbox.machines;

        # opencode go translates anthropic messages for every model of its subscription
        api-keys.claude = [
          {
            name = "opencode-go";
            prefix = "opencode-go";

            base-url = "https://opencode.ai/inference/go/anthropic";
            headers.x-opencode-session = "$X-Claude-Code-Session-Id"; # go refuses requests without a session id and doesn't recognize claude's own header in what cliproxyapi sends

            # cliproxyapi can't list go's models itself; take the ones worth their share of the allowance and a free one for the gateway's reviewer and helper
            models =
              lib.mapAttrsToList (name: display-name: {
                inherit name display-name;

                is-compat = true; # keep go's thinking blocks, which come with empty signatures; cliproxyapi drops them from the history otherwise
                thinking.levels = ["low" "medium" "high" "xhigh" "max"]; # pass every effort through: go fits it to the model, cliproxyapi rejects a level a model doesn't list
              }) {
                # keep-sorted start
                "glm-5.3" = "GLM-5.3";
                "hy4-flash-free" = "Hy4 Flash Free";
                "kimi-k3.1-pro" = "Kimi K3.1 Pro";
                # keep-sorted end
              };

            keys = [{api-key._secret = config.sops.secrets."services/cliproxyapi/api-keys/opencode-go".path;}];
          }
        ];

        management = {
          secret-key._secret = config.sops.secrets."services/cliproxyapi/management-key".path;

          disable-control-panel = true; # the panel is downloaded from github
        };

        routing = {
          force-model-prefix = true; # a prefixed account serves only models asked with its prefix

          session-affinity = true; # prompt cache is per account; round-robin loses it on every switch
        };

        multimedia.disable-image-generation = "chat"; # cliproxyapi adds an image tool to codex requests; claude drops the images, the quota is spent anyway
      };
    };
  };

  systemd.services = let
    # shared by services that poll providers through the management api
    shared = {
      wantedBy = ["multi-user.target"];

      after = ["cliproxyapi.service"];

      environment = {
        CLIPROXYAPI_URL = "http://127.0.0.1:${toString config.services.cliproxyapi.settings.server.port}"; # management answers only local callers

        # let quota requests send the same `User-Agent` and `Originator` as cliproxyapi does with its own codex requests
        CLIPROXYAPI_CODEX_HEADERS = pkgs.runCommand "cliproxyapi-codex-headers.json" {nativeBuildInputs = [pkgs.jq];} ''
          read_constant() {
            grep --only-matching --perl-regexp "^\s*$1\s*=\s*\"\K[^\"]+" ${config.services.cliproxyapi.package.src}/internal/runtime/executor/codex_executor_request.go
          }

          user_agent=$(read_constant codexUserAgent)
          originator=$(read_constant codexOriginator)

          jq --null-input --arg user_agent "$user_agent" --arg originator "$originator" '{"User-Agent": $user_agent, Originator: $originator}' >$out
        '';
      };

      serviceConfig = {
        DynamicUser = true;

        LoadCredential = ["management-key:${config.sops.secrets."services/cliproxyapi/management-key".path}"];

        Restart = "always";
        RestartSec = 2;
      };
    };
  in {
    # keep claude accounts out of cooldowns; reopen the others when their shared quota recovers before the cached reset
    cliproxyapi-cooldown-reset = lib.mkMerge [
      shared

      {serviceConfig.ExecStart = lib.getExe pkgs.cliproxyapi-cooldown-reset;}
    ];

    # starts 5h windows when the learned demand gets the most out of them, longer ones once the 5h one runs; routes to the account whose 5h window resets soonest
    cliproxyapi-warmup = lib.mkMerge [
      shared

      {
        serviceConfig = {
          StateDirectory = "cliproxyapi-warmup";

          LoadCredential = ["low-priority-accounts.json:${config.sops.templates."services/cliproxyapi/low-priority-accounts.json".path}"];

          ExecStart = lib.getExe pkgs.cliproxyapi-warmup;
        };
      }
    ];
  };

  # `sudo --user cliproxyapi cliproxyapi-login <provider>`: the token has to land in the service's own directory
  # open the printed url locally and paste the localhost url it redirects to when the login asks
  environment.systemPackages = [
    (pkgs.writeShellApplication {
      name = "cliproxyapi-login";

      runtimeInputs = with pkgs; [
        # keep-sorted start
        config.services.cliproxyapi.package
        jq
        moreutils
        # keep-sorted end
      ];

      excludeShellChecks = (import ../../../../../shared.nix).ignoredShellcheckRules;

      text = ''
        provider=$1

        # the service can't rewrite a token file written as root, so after a restart it reads a refresh token that was already rotated
        if [[ $(id --user --name) != ${config.systemd.services.cliproxyapi.serviceConfig.User} ]]; then
          echo "run as the service user: sudo --user ${config.systemd.services.cliproxyapi.serviceConfig.User} cliproxyapi-login $provider" >&2

          exit 1
        fi

        # cliproxyapi fails to get its working directory when the service user can't enter it, such as the home `sudo` comes from
        cd ${config.systemd.services.cliproxyapi.serviceConfig.WorkingDirectory}

        cliproxyapi --config ${config.systemd.services.cliproxyapi.serviceConfig.WorkingDirectory}/config.yaml --no-browser --$provider-login

        # the prefix pins a model to its provider; claude asks for bare ids
        for file in ${config.services.cliproxyapi.settings.oauth.auth-dir}/*.json; do
          jq 'if .type == "claude" then . else .prefix = .type end' $file | sponge $file
        done
      '';
    })
  ];
}
