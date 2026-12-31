{
  # keep-sorted start
  config,
  lib',
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  sops = {
    secrets = let
      cliproxyapiSecret.restartUnits = ["cliproxyapi.service"];
    in
      {
        "services/cliproxyapi/management-key".restartUnits = [
          # keep-sorted start
          "cliproxyapi-cooldown-reset.service"
          "cliproxyapi-quotas.service"
          "cliproxyapi-warmup.service"
          "cliproxyapi.service"
          # keep-sorted end
        ];

        # keep-sorted start
        "services/cliproxyapi/low-priority-accounts/claude/danil" = {};
        "services/cliproxyapi/low-priority-accounts/claude/zikkk" = {};
        "services/cliproxyapi/unwarmed-accounts/claude/danil" = {};
        # keep-sorted end

        "credentials/openrouter/api-key" = cliproxyapiSecret;

        # keep-sorted start
        "services/cliproxyapi/users/alex/inference-key" = cliproxyapiSecret;
        "services/cliproxyapi/users/danil/inference-key" = cliproxyapiSecret;
        "services/cliproxyapi/users/hilorioze/inference-key" = cliproxyapiSecret;
        # keep-sorted end
      }
      // lib.mapAttrs' (name: _machine: lib.nameValuePair "services/cliproxyapi/users/hermes-${name}/inference-key" cliproxyapiSecret) config.virtualisation.agentbox.machines;

    templates = {
      "services/cliproxyapi/low-priority-accounts.json" = {
        content = builtins.toJSON {
          # in spending order, from priority `0` down, below dynamically ranked accounts
          claude = [
            config.sops.placeholder."services/cliproxyapi/low-priority-accounts/claude/zikkk"
            config.sops.placeholder."services/cliproxyapi/low-priority-accounts/claude/danil"
          ];

          codex = [
            "norecha.ris@gmail.com plus"
            "norecha.ris@gmail.com"
          ];
        };

        restartUnits = ["cliproxyapi-warmup.service"];
      };

      "services/cliproxyapi/unwarmed-accounts.json" = {
        content = builtins.toJSON {
          claude = [config.sops.placeholder."services/cliproxyapi/unwarmed-accounts/claude/danil"];
        };

        restartUnits = ["cliproxyapi-warmup.service"];
      };
    };
  };

  services = {
    traefik.dynamicConfigOptions.http = {
      routers.cliproxyapi = {
        entryPoints = ["https"];
        rule = "Host(`cliproxyapi.${config.networking.domain}`) && (PathPrefix(`/v1/`) || Path(`/healthz`))"; # keep management and oauth callbacks private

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
            {_secret = config.sops.secrets."services/cliproxyapi/users/alex/inference-key".path;}
            {_secret = config.sops.secrets."services/cliproxyapi/users/danil/inference-key".path;}
            {_secret = config.sops.secrets."services/cliproxyapi/users/hilorioze/inference-key".path;}
            # keep-sorted end
          ]
          ++ lib.mapAttrsToList (name: _machine: {_secret = config.sops.secrets."services/cliproxyapi/users/hermes-${name}/inference-key".path;}) config.virtualisation.agentbox.machines;

        api-keys.claude = [
          {
            name = "openrouter";
            prefix = "openrouter";

            base-url = "https://openrouter.ai/api";

            models = map (model:
              model
              // {
                is-compat = true; # keep reasoning in the history of openai-format requests; cliproxyapi drops it otherwise
                thinking.levels = ["low" "medium" "high" "xhigh" "max"]; # cliproxyapi drops effort and thinking of a model without levels; openrouter fits every level to the model
              }) [
              # keep-sorted start block=yes newline_separated=yes
              {
                name = "deepseek/deepseek-v4.1-flash-1214";
                alias = "deepseek-v4.1-flash";

                display-name = "DeepSeek V4.1 Flash";
              }

              {
                name = "nvidia/nemotron-3-ultra-550b-a55b:free";
                alias = "nemotron-3-ultra";

                display-name = "Nemotron 3 Ultra (free)";
              }

              {
                name = "nvidia/nemotron-3.5-lightning:free";
                alias = "nemotron-3.5-lightning";

                display-name = "Nemotron 3.5 Lightning (free)";
              }

              {
                name = "nvidia/nemotron-3.5-super-vl:free";
                alias = "nemotron-3.5-super-vl";

                display-name = "Nemotron 3.5 Super VL (free)";
              }

              {
                name = "recursive/flint-v1.1:free";
                alias = "flint-1.1";

                display-name = "Flint 1.1 (free)";
              }
              # keep-sorted end
            ];

            keys = [{api-key._secret = config.sops.secrets."credentials/openrouter/api-key".path;}];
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

        # openrouter picks a host for each conversation; claude can't tell it which ones to take
        requests.payload.override = [
          {
            models = [
              {
                name = "deepseek/deepseek-v4.1-flash*";

                protocol = "claude";
              }
            ];

            params.provider = {
              order = ["modelrun" "fireworks/spot/flex"]; # cheapest when most of the context is read from cache

              zdr = true; # only hosts that don't store requests

              ignore = ["primalabs"]; # cheap on the list, dear on cache reads

              # dollars per million tokens
              max_price = {
                prompt = 0.075;
                completion = 0.45;
              };
            };
          }
        ];

        upstream.claude.header-defaults.native-entrypoints = ["headless"]; # label of `claude -p` in hilorioze's wrapper; cliproxyapi rewrites labels it doesn't know

        multimedia = {
          disable-image-generation = "chat"; # cliproxyapi adds an image tool to codex requests; claude drops the images, the quota is spent anyway

          codex-video = true; # let codex models watch an mp4 uploaded to `/v1/files`
        };
      };
    };
  };

  systemd.services = let
    # shared by services that poll providers through the management api
    shared = {
      wantedBy = ["multi-user.target"];

      after = ["cliproxyapi.service"];
      requires = ["cliproxyapi.service"];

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
      lib'.systemd.hardening

      shared

      {serviceConfig.ExecStart = lib.getExe pkgs.cliproxyapi-cooldown-reset;}
    ];

    # tells cliproxyapi's clients what is left of each account's windows, from the headers of its last answer or the provider's usage api
    cliproxyapi-quotas = lib.mkMerge [
      lib'.systemd.hardening

      shared

      {
        environment = {
          CLIPROXYAPI_QUOTAS_HOST = "127.0.0.1";
          CLIPROXYAPI_QUOTAS_PORT = "8316";
        };

        serviceConfig.ExecStart = lib.getExe pkgs.cliproxyapi-quotas;
      }
    ];

    # starts 5h windows when the learned demand gets the most out of them, longer ones once the 5h one runs; routes to the account whose 5h window resets soonest
    cliproxyapi-warmup = lib.mkMerge [
      lib'.systemd.hardening

      shared

      {
        serviceConfig = {
          StateDirectory = "cliproxyapi-warmup";

          LoadCredential = [
            # keep-sorted start
            "low-priority-accounts.json:${config.sops.templates."services/cliproxyapi/low-priority-accounts.json".path}"
            "unwarmed-accounts.json:${config.sops.templates."services/cliproxyapi/unwarmed-accounts.json".path}"
            # keep-sorted end
          ];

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
