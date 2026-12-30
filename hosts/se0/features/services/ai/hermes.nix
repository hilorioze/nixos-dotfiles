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
    secrets = lib.mkMerge (lib.mapAttrsToList (name: _machine: let
        agentSecret.restartUnits = ["hermes-${name}.service"];
      in {
        "services/hermes/agents/${name}/telegram/bot-token" = agentSecret;

        "services/hermes/agents/${name}/telegram/chat" = agentSecret; # a dm's id is the id of the person the agent talks to
        "services/hermes/agents/${name}/telegram/allowed-users" = agentSecret;

        "services/hermes/agents/${name}/ssh/private-key" = agentSecret;

        "services/cliproxyapi/users/hermes-${name}/inference-key" = agentSecret;

        "services/hermes/agents/${name}/mcpproxy/api-key" = agentSecret;

        "services/hermes/provider-keys/${name}" = agentSecret;

        "credentials/groq/api-key" = agentSecret;
      })
      config.virtualisation.agentbox.machines);

    templates =
      lib.mapAttrs' (name: _machine:
        lib.nameValuePair "services/hermes/agents/${name}.env" {
          content = ''
            TELEGRAM_BOT_TOKEN=${config.sops.placeholder."services/hermes/agents/${name}/telegram/bot-token"}

            TELEGRAM_GROUP_ALLOWED_CHATS=${config.sops.placeholder."services/hermes/agents/${name}/telegram/chat"}
            TELEGRAM_ALLOWED_USERS=${config.sops.placeholder."services/hermes/agents/${name}/telegram/allowed-users"}

            TELEGRAM_HOME_CHANNEL=${config.sops.placeholder."services/hermes/agents/${name}/telegram/chat"}

            CLIPROXYAPI_API_KEY=${config.sops.placeholder."services/cliproxyapi/users/hermes-${name}/inference-key"}

            MCPPROXY_API_KEY=${config.sops.placeholder."services/hermes/agents/${name}/mcpproxy/api-key"}

            GROQ_API_KEY=${config.sops.placeholder."credentials/groq/api-key"}
          '';
        })
      config.virtualisation.agentbox.machines;
  };

  programs.ssh.knownHosts =
    lib.mapAttrs' (name: machine:
      lib.nameValuePair "agentbox-${name}" {
        hostNames = [machine.address];

        publicKey = machine.sshHostKey;
      })
    config.virtualisation.agentbox.machines;

  # ssh looks its own user up, and a dynamic one resolves only through nscd, which openresolv restarts on every dns change
  users = lib.mkMerge (lib.mapAttrsToList (name: _machine: {
      users."hermes-${name}" = {
        isSystemUser = true;

        group = config.users.groups."hermes-${name}".name;

        home = "/var/lib/${config.systemd.services."hermes-${name}".serviceConfig.StateDirectory}"; # hermes keeps state under `~` too, such as its gateway locks in `~/.local/state`
      };

      groups."hermes-${name}" = {};
    })
    config.virtualisation.agentbox.machines);

  # every agentbox's agent is a hermes gateway here and runs its commands in its agentbox
  systemd.services = let
    package = pkgs.hermes-agent.override {
      inherit (pkgs.hermes-cliproxyapi-quotas) extraPythonPackages;

      defaultDependencyGroups = [
        # keep-sorted start
        "mcp" # for each agentbox's mcp proxy
        "messaging"
        # keep-sorted end
      ];
    };
  in
    lib.mapAttrs' (name: machine:
      lib.nameValuePair "hermes-${name}" (lib.mkMerge [
        lib'.systemd.hardening

        rec {
          description = "Hermes gateway of the ${name} agentbox";

          wantedBy = ["multi-user.target"];

          after = ["network-online.target"];
          wants = ["network-online.target"];

          reloadIfChanged = true; # a deploy waits for the running turns to finish instead of cutting them off

          path = with pkgs; [
            # keep-sorted start
            gnutar # the terminal uploads files to the agentbox as a local `tar` piped into ssh
            openssh # the terminal runs every command over ssh
            # keep-sorted end
          ];

          environment = {
            HERMES_HOME = "%S/${serviceConfig.StateDirectory}";
            HERMES_MANAGED_DIR = "%t/${serviceConfig.RuntimeDirectory}/managed"; # the providers and the default model picked in telegram, merged over `config.yaml`

            CLIPROXYAPI_QUOTAS_URL = with config.systemd.services.cliproxyapi-quotas.environment; "http://${CLIPROXYAPI_QUOTAS_HOST}:${CLIPROXYAPI_QUOTAS_PORT}";
          };

          # hermes writes `config.yaml` itself, but only to record which hints it has shown; everything else is replaced by the settings here on every start
          preStart = let
            cliproxyapi = {
              base_url = "http://127.0.0.1:${toString config.services.cliproxyapi.settings.server.port}/v1";

              key_env = "CLIPROXYAPI_API_KEY";
            };

            telegramApiUrl = "https://telegram-bot-api.${config.networking.domain}"; # telegram's own server gives bots files of up to 20 MB, this one up to 2 GB

            settings = {
              # `/model` and `/reasoning` switch the model and its effort for the chat's session
              model =
                cliproxyapi
                // {
                  provider = "custom";

                  default = "codex/gpt-6.3-astra"; # at its default medium effort it beats sol at max on artificial analysis' index for less
                };

              quick_commands =
                lib.mapAttrs (_command: model: {
                  type = "alias";

                  target = "/model ${model}";
                }) {
                  # keep-sorted start
                  astra = "codex/gpt-6.3-astra";
                  deepseek = "openrouter/deepseek-v4.1-flash";
                  # keep-sorted end
                };

              providers.custom =
                cliproxyapi # a `providers` entry without an endpoint hides the live catalog from `/model`
                // {
                  name = "CLIProxyAPI";
                };

              # the review after each turn rewrites skills and memory from the chat; astra turns consents given there into bans
              auxiliary.background_review =
                cliproxyapi
                // {
                  provider = "custom";

                  model = "codex/gpt-6.1-sol";
                };

              # codex serves its image models only on `/v1/images/generations` and `/v1/images/edits`, which the openai provider calls
              image_gen = {
                provider = "openai";

                openai = cliproxyapi // {model = "codex/gpt-image-2";}; # the id codex itself sends; codex's image endpoint ignores the model, `size` and `quality` and picks them itself
              };

              # chatgpt's transcription isn't reachable through cliproxyapi; groq runs whisper for free
              stt = {
                provider = "groq";

                language = ""; # detect it; hermes assumes english otherwise
              };

              web = {
                search_backend = "openai-native"; # send the built-in `web_search`; cliproxyapi runs each provider's own search

                openai_native =
                  cliproxyapi
                  // {
                    # openrouter bills every search of its models
                    native_models = [
                      # keep-sorted start
                      "claude-"
                      "codex/"
                      # keep-sorted end
                    ];

                    model = "codex/gpt-6-luna"; # searches for the other models
                  };

                keyless_rescue = false; # a failed search reaches the agent as an error instead of quietly coming from the keyless search engines
              };

              # the gateway reads its terminal settings only from `config.yaml` and `.env` in `HERMES_HOME`, never from its own environment
              terminal = {
                backend = "ssh";

                ssh_host = machine.address;

                ssh_user = "agent";

                ssh_key = "/run/credentials/hermes-${name}.service/ssh-key";
              };

              mcp_servers = {
                # every mcp server the agent installs runs in the agentbox, behind its mcpproxy
                mcpproxy = {
                  url = "http://${machine.address}:${toString config.virtualisation.agentbox.mcpProxy.port}/mcp";

                  headers.X-API-Key = "\${MCPPROXY_API_KEY}"; # hermes fills it in from its environment when it connects
                };

                # runs here, so the bot token stays out of the agentbox
                telegram = {
                  command = lib.getExe pkgs.dynamic-telegram-bot-api-mcp;

                  env = {
                    TELEGRAM_BOT_TOKEN = "\${TELEGRAM_BOT_TOKEN}";

                    TELEGRAM_API_BASE_URL = telegramApiUrl;

                    TELEGRAM_SCHEMA_MAX_AGE_HOURS = toString (10 * 365 * 24); # the catalog in the package is read-only, so a refresh at start can only fail
                  };

                  tools.exclude = ["telegram_refresh_schema"]; # it would write the catalog
                };
              };

              plugins.enabled = ["open-topic"]; # hermes finds plugins in `$HERMES_HOME/plugins` but loads only the ones listed here

              memory = {
                memory_char_limit = 8192;
                user_char_limit = 8192;
              };

              agent = {
                disabled_toolsets = [
                  # keep-sorted start
                  "browser" # the agentbox's playwright behind its mcpproxy drives the browser instead
                  "computer_use" # would drive the desktop of se0, not of the agentbox
                  "connections" # installs catalog mcp servers as processes on se0 without asking in telegram, instead of behind the agentbox's mcpproxy
                  "delegation" # a subagent works in the same agentbox, but telegram never shows its tool calls
                  # keep-sorted end
                ];

                # hermes reads context files such as `AGENTS.md` only from its own host, so the agent learns about its agentbox's repo from here
                environment_hint =
                  ''
                    What follows describes your environment and the defaults that work in it. They save you time and don't limit what you may do: when someone asks for another way, do it their way.

                    Your terminal is `agentbox-${name}`, a persistent NixOS container that belongs to you. Its system, services and your home are declared in your own repository `~/projects/agentbox-${name}` there, which you commit, push and deploy yourself. Read its `AGENTS.md` before changing the system, installing software or publishing a service. A new agentbox has only an empty `git init` there, where `git pull` has no branch to track: run `git fetch origin` and `git switch main` once.

                    Software you keep is declared in that repository and deployed; what `nix profile`, `nix-env` or `pip install` adds is missing from the configuration and lost in a rebuild. A tool you need only now runs without installing: `nix shell nixpkgs#<package> --command <program>`.

                    Hermes itself runs on ${config.networking.hostName}, outside the agentbox. Your skills, memory and sessions live there and are reached through Hermes' own tools such as `skill_view`, `skill_manage` and `memory`, while the terminal and file tools act inside the agentbox. Files from the chat, which Hermes names as `/var/lib/hermes/${name}/cache/…`, are in `~/.hermes/cache/…` for your terminal.

                    Hermes' settings are written anew at each start from `hosts/${config.networking.hostName}/features/services/ai/hermes.nix` in https://github.com/hilorioze/nixos-dotfiles, which hilorioze deploys: for a change there, prepare a patch. In the chat, people switch your model with `/model`, its effort with `/reasoning` and add API providers with `/providers`.

                    Behind your mcpproxy are the MCP servers of your agentbox: `playwright` for the browser, `nixos` for packages and options, and whatever else its configuration adds. `retrieve_tools` finds their tools and names the `call_tool_*` that runs each. Videos, web pages and code hosts have no server there; for those you have your own tools and the command line.

                    Your browser is shared with the people you work for, who see and control it at https://browser.${name}.${config.virtualisation.agentbox.domain}. It opens sites that refuse plain requests, such as Reddit. When someone asks you for an account somewhere, go through the registration yourself, with the form, the password and the code from the mail. When you can't go on without a person, because the site wants their own login or a captcha doesn't let you through, send them that link and tell them what to do there.

                    All agentboxes on ${config.networking.hostName} share ${config.systemd.slices.machine-agentbox.sliceConfig.MemoryMax} of memory, and every tab your browser keeps open holds its share until `browser_tabs` closes it.

                    yt-dlp and gallery-dl already go out through a home proxy, since YouTube asks ${config.networking.hostName}'s address to sign in, and already use the shared logins of the cookie browser at home, which reach `~/.local/share/cookies.txt` every five minutes. When a site still wants an account, ask the people you work for to log in to it there; for a login only your own browser has, pass `--cookies-from-browser chromium+basictext:~/.local/share/chromium/Default` to yt-dlp.

                    An image already visible in the conversation needs no tool call. For a path, link or `[screenshot]` placeholder, `read_image` loads the image directly into your context. On models without native image input, `vision_analyze` sends the image and your question to a vision model and returns text. Both accept a `region` for a closer look.

                    To judge or describe a video or a recording, go through all of it yourself with `read_video` or `read_audio`. Subtitles, transcripts and still frames help to find a moment, but the voices, the sound and the editing are not in them.

                    `image_generate` calls an image model and returns only pixels: it is for pictures and for editing them. Vector graphics, diagrams and charts you draw yourself in code, an SVG from its own paths and shapes rather than by tracing a picture.

                    A `MEDIA:` path in your reply may point into your agentbox: the gateway copies a file of up to 50 MB from there to the chat.

                    The `telegram` tools reach the whole Bot API with the token of your gateway: `telegram_search_methods` finds a method, `telegram_get_method` lists its parameters and `telegram_call_method` runs it, where deleting and banning methods need `confirm: true`. They run on ${config.networking.hostName} and can't read files of your agentbox. Your gateway receives its messages with `getUpdates`, so calling `getUpdates`, `setWebhook`, `deleteWebhook`, `logOut` or `close` on your bot cuts it off.

                    To stay silent in Telegram, reply with exactly `[SILENT]`. An empty response triggers retries.
                  ''
                  + lib.optionalString (name == "hilorioze") ''

                    `~/claude-memory` in your agentbox is a read-only copy of what Claude Code remembers about hilorioze: how they like to work, their hosts, devices, projects and past decisions, as Markdown cards indexed by `MEMORY.md`. Read the index and the cards a topic needs before asking them to explain it again. Never create, change or delete anything there: the copy only receives, and a file you touch turns into conflict copies once Claude Code updates it. What you want to remember goes into your own `memory`.
                    The cards were written on hilorioze's desktops hilonix and lelonix, so their paths are paths there: `~/Documents/claude/memory/` is your `~/claude-memory/`, while everything else they name (the rest of `~/Documents/claude`, `~/.cache/claude`, `~/projects`, `/nix/store` paths, `ssh agent@…` commands) lives on those desktops and isn't reachable from your agentbox. Take such paths as references to what exists there; when you need one of those files, ask hilorioze for it.
                  '';
              };

              group_sessions_per_user = false; # everyone in the chat shares one session

              compression = {
                threshold_tokens = 297000; # where claude code compacts its own sessions; by default hermes waits for half of astra's 1.05M window

                idle_compact_after_seconds = 3240; # summarize a chat idle for 54 min in the background while its context is still cached, so the next message doesn't wait for it
              };

              approvals = {
                mode = "off"; # commands run in the agentbox, so they go through without the classifier or a confirmation; the hardline blocklist still applies

                destructive_slash_confirm = false; # `/new`, `/reset` and `/undo` act at once instead of asking to confirm first
              };

              streaming.enabled = true; # stream replies as they're written; a group gets edits of one message, a dm telegram's native drafts

              gateway.max_inbound_media_bytes = 2 * 1024 * 1024 * 1024; # hermes refuses received files over 128 MiB by default; take files up to the 2 GiB its telegram adapter allows with a bot api server

              platforms.telegram.extra = {
                base_url = telegramApiUrl;

                base_file_url = telegramApiUrl;

                allow_silence = true; # accept `[SILENT]` even on replies to the bot
              };

              display = {
                busy_input_mode = "steer"; # a message sent during a turn reaches the agent after its next tool call instead of interrupting the turn; its pictures and files arrive as paths

                memory_notifications = "verbose";

                # show the model, what is left on the account that served the reply, how full the context is and the session, in the order of claude code's status line
                runtime_footer = {
                  enabled = name != "cat";

                  fields = [
                    "model_effort"
                    "account_quota"
                    "context_usage"
                    "session_id"
                  ];
                };

                platforms.telegram = {
                  tool_progress = "verbose"; # telegram hides tool calls by default; show each one as it runs, with a terminal command whole, while "all" cuts it to one line

                  tool_preview_length = 0; # telegram cuts the arguments of the other tools to 40 characters by default; 0 shows them whole, split over as many messages as needed
                };
              };
            };
          in ''
            mkdir --parents $HERMES_HOME/plugins/model-providers $RUNTIME_DIRECTORY/{cliproxyapi-quotas,managed}

            # hermes copies the provider directory with its permissions and can't rename a read-only copy; link the files into a writable directory
            ln --symbolic --force --no-dereference ${pkgs.hermes-cliproxyapi-quotas}/* $RUNTIME_DIRECTORY/cliproxyapi-quotas
            ln --symbolic --force --no-dereference $RUNTIME_DIRECTORY/cliproxyapi-quotas $HERMES_HOME/plugins/model-providers/cliproxyapi-quotas

            ln --symbolic --force --no-dereference ${pkgs.hermes-open-topic} $HERMES_HOME/plugins/open-topic

            config_file=$HERMES_HOME/config.yaml
            settings_file=${pkgs.runCommand "hermes-${name}-settings.json" {nativeBuildInputs = [pkgs.jq];} ''
              # hermes applies `model.supports_vision` to every model, including ones selected with `/model`
              jq --slurpfile registry ${config.services.cliproxyapi.package.src}/internal/registry/models/models.json '
                .providers.custom.models = ($registry[0] | [
                  .claude[],
                  (to_entries[] | select(.key | startswith("codex-")) | .value[] | .id = ("codex/" + .id))
                ] | map(select(.supportedInputModalities != null) | {
                  key: .id,
                  value: {
                    supports_vision: (.supportedInputModalities | contains(["image"])),
                    supports_audio: (.supportedInputModalities | contains(["audio"]))
                  }
                }) | from_entries)
              ' ${pkgs.writeText "hermes-${name}.json" (builtins.toJSON settings)} >$out
            ''}

            if [[ -s $config_file ]]; then
              ${lib.getExe pkgs.yq-go} eval-all --inplace '((select(fileIndex == 0) | pick(["onboarding"])) * select(fileIndex == 1)) | (.. | select(tag == "!!map" or tag == "!!seq")) style=""' $config_file $settings_file
            else
              ${lib.getExe pkgs.yq-go} --output-format=yaml $settings_file >$config_file
            fi
          '';

          serviceConfig = {
            User = config.users.users."hermes-${name}".name;

            RuntimeDirectory = "hermes-${name}";
            StateDirectory = "hermes/${name}";

            # the sandbox hides `/run/secrets`
            LoadCredential = [
              # keep-sorted start
              "provider-key:${config.sops.secrets."services/hermes/provider-keys/${name}".path}"
              "ssh-key:${config.sops.secrets."services/hermes/agents/${name}/ssh/private-key".path}"
              # keep-sorted end
            ];

            EnvironmentFile = config.sops.templates."services/hermes/agents/${name}.env".path;

            # hermes reads host files outside its tools, such as any `MEDIA:` path a reply names, which it sends to the chat; the agent's files live in its agentbox, so the gateway sees only the world-readable `/nix/store` and `/etc` and its own state
            TemporaryFileSystem = [
              # keep-sorted start
              "/efi:ro"
              "/media:ro"
              "/mnt:ro"
              "/nix/var:ro"
              "/opt:ro"
              "/run:ro"
              "/srv:ro"
              "/var:ro"
              # keep-sorted end
            ];
            ProcSubset = "pid";

            ExecStart = "${lib.getExe' package "hermes"} gateway run";
            ExecReload = "${lib.getExe' pkgs.coreutils "kill"} -USR1 $MAINPID"; # hermes restarts itself once no turn is running; sigterm interrupts them
            ExecStop = "-${package.hermesVenv}/bin/python3 -m gateway.systemd_stop_mark"; # without the mark hermes takes systemd's sigterm for an unexpected kill and exits 1

            Restart = "on-failure";
            RestartSec = 0; # start a drained hermes at once; `switch-to-configuration` fails the deploy while a unit waits in auto-restart after a nonzero exit such as 75

            # hermes exits 75 to be started again after it drains itself, and 78 on a fatal config error such as a bot token another gateway holds, which a restart won't fix
            SuccessExitStatus = 75;
            RestartForceExitStatus = 75;
            RestartPreventExitStatus = 78;
          };
        }
      ]))
    config.virtualisation.agentbox.machines;
}
