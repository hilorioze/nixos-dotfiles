{
  # keep-sorted start
  config,
  inputs,
  lib,
  outputs,
  pkgs,
  # keep-sorted end
  ...
}: let
  # gateway sessions get a config dir of their own, so their `/model` pick doesn't become the native default
  gatewayConfigDir = "${config.programs.claude-code.configDir}-gateway";

  gatewayUrl = "https://claude-code-gateway.${outputs.nixosConfigurations.se0.config.networking.domain}";

  remoteControlProxyPort = 8319;

  draftDir = "${config.xdg.stateHome}/claude/drafts";
  tmpDir = "${config.xdg.cacheHome}/claude/tmp"; # session scratchpads outlive a reboot here; `/tmp` is cleaned on boot
in {
  sops.secrets = {
    # keep-sorted start
    "apps/claude-code-action-checker/cliproxyapi-inference-key" = {};
    "apps/claude-remote-control-proxy/claude-code-gateway-token" = {};
    # keep-sorted end

    # keep-sorted start
    "apps/syncthing/folders/claude-memory/encryption-password" = {};
    "apps/syncthing/folders/claude/encryption-password" = {};
    # keep-sorted end
  };

  programs = {
    git.ignores = [
      ".claude/worktrees/" # worktrees are nested repositories, which `git add --all` would stage as gitlinks
      "CLAUDE.local.md" # private project instructions
    ];

    claude-code = {
      enable = true;

      package = pkgs.symlinkJoin {
        name = "claude-code";

        inherit (pkgs.claude-code-with-node) version;

        paths = [pkgs.claude-code-with-node]; # the wakatime plugin hooks need node

        nativeBuildInputs = [pkgs.makeWrapper];

        # `CLAUDE_CODE_GATEWAY=1` runs claude through the gateway, which adds the models of every cliproxyapi account to `/model`
        postBuild = let
          promptEditor = pkgs.writers.writePython3 "claude-code-prompt-editor" {
            libraries = [pkgs.atomic-file];

            doCheck = false; # treefmt already lints the script with ruff
          } (builtins.readFile ./claude-code-prompt-editor.py);
        in ''
          wrapProgram $out/bin/${pkgs.claude-code-with-node.meta.mainProgram} \
            --set VISUAL "${promptEditor} ${draftDir} ${tmpDir} ${config.home.sessionVariables.EDITOR}" \
            --set CLAUDE_CODE_TMPDIR ${tmpDir} \
            --run ${lib.escapeShellArg ''
            if [[ -n ''${CLAUDE_CODE_GATEWAY-} ]]; then
              export CLAUDE_CONFIG_DIR=${gatewayConfigDir}
            else
              export HTTPS_PROXY=http://127.0.0.1:${toString remoteControlProxyPort} NODE_EXTRA_CA_CERTS=${config.xdg.stateHome}/${config.systemd.user.services.claude-remote-control-proxy.Service.StateDirectory}/mitmproxy-ca-cert.pem # move remote control to its own account, whatever claude is logged in to

              unset CLAUDE_CONFIG_DIR # a claude started from a gateway session with `CLAUDE_CODE_GATEWAY=` still inherits it
            fi

            for argument in "$@"; do
              if [[ $argument == -p || $argument == --print ]]; then
                export CLAUDE_CODE_ENTRYPOINT=headless # the default `sdk-cli` uses up the 5h limit about twice as fast as a chat
              fi
            done
          ''}
        '';

        inherit (pkgs.claude-code-with-node) meta;
      };

      enableMcpIntegration = true;

      plugins = {
        # keep-sorted start by_regex=([\w-]+)(?:\s=|;)
        inherit (inputs) claude-code-wakatime;
        frontend-design = "${inputs.claude-plugins-official}/plugins/frontend-design";
        # keep-sorted end
      };

      lspServers = {
        # keep-sorted start block=yes newline_separated=yes
        nil = {
          command = lib.getExe pkgs.nil;

          extensionToLanguage.".nix" = "nix";
        };

        pyright = {
          command = lib.getExe' pkgs.pyright "pyright-langserver";
          args = ["--stdio"];

          extensionToLanguage = {
            # keep-sorted start
            ".py" = "python";
            ".pyi" = "python";
            # keep-sorted end
          };
        };
        # keep-sorted end
      };

      settings = {
        autoCompactWindow = 500000; # actually triggers at 467k (reserves 20k output + 13k buffer)
        idleCompaction = false; # disable the extra summary request before an idle chat's prompt cache expires

        autoMemoryDirectory = config.services.syncthing.settings.folders.claude-memory.path; # global memory; shared between hosts

        disableAgentView = true; # disable background sessions: `claude agents`, `--bg`, `/background`, ← and the daemon behind them

        attribution = false; # requires claude 2.1.281+; older versions skip the whole settings file

        includeGitInstructions = false; # use the git workflow from memory

        worktree.baseRef = "head"; # start worktrees from the local HEAD with its unpushed commits; the default is `origin/<default branch>`

        awaySummaryEnabled = false; # disable the "※ recap" block generated after being away
        promptSuggestionEnabled = false; # disable the guess of the next message, a model request over the whole conversation after every reply
        autoDreamEnabled = false; # disable the background memory consolidation, a main model agent over the memory directory and recent sessions

        remoteControlAtStartup = true; # keep every session reachable from the phone

        preferredNotifChannel = "terminal_bell"; # `auto` ignores konsole; bell triggers a notification
        inputNeededNotifEnabled = true; # ping the phone on prompt (permission or question)
        agentPushNotifEnabled = true; # let claude ping me when it has something worth interrupting for

        switchModelsOnFlag = false; # pause a session flagged by the safeguards instead of switching it to the fallback model; the default is `true`

        feedbackDrafts = "off"; # disable the "✻ Bug report drafted" card and the `SendFeedback` tool

        verbose = true; # show full tool output

        tui = "default"; # print into the terminal's scrollback and leave the mouse to konsole

        env = {
          CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY = "1"; # disable the "How is Claude doing this session?" survey

          CLAUDE_CODE_DISABLE_REFUSAL_FALLBACK = "1"; # stop on a safeguards flag instead of asking or switching models
          CLAUDE_CODE_DISABLE_REFUSAL_RETRY = "1"; # don't resend a flagged request on the same model

          DISABLE_ERROR_REPORTING = "1"; # not `DISABLE_TELEMETRY`: it also turns off the server-side feature flags remote control depends on
        };

        statusLine = {
          type = "command";

          command = lib.getExe pkgs.claude-code-status-line;
        };

        hooks = lib.mkMerge [
          # keep the computer awake and the displays on while claude works
          (let
            # hooks run under `sh -c`, whose parent is the claude process; an inhibitor per process lets parallel sessions release only their own
            mkInhibitorHook = action: unitType: {
              type = "command";

              command = "${lib.getExe' pkgs.systemd "systemctl"} --user ${action} claude-inhibit@$PPID.${unitType}";
            };

            holdInhibitor = mkInhibitorHook "restart" "timer"; # the timer pulls the inhibitor in, restarting it only moves the lease end
            releaseInhibitor = mkInhibitorHook "stop" "service";
          in {
            # a turn starts with a prompt or, woken by a finished background task, with a tool call
            UserPromptSubmit = [{hooks = [holdInhibitor];}];
            PreToolUse = [{hooks = [holdInhibitor];}];

            # not `Stop`: an interrupted turn skips it; `idle_prompt` comes as soon as a turn ends (`messageIdleNotifThresholdMs = 0`) and its background agents are done, `permission_prompt` after 6s of an unanswered permission dialog
            Notification = [
              {
                matcher = "idle_prompt|permission_prompt";

                hooks = [releaseInhibitor];
              }
            ];
          })

          # keep the memory within its budgets and layout, and the cards each action needs (`gates.toml`) in context
          (let
            mkMemoryToolCommand = script: "${lib.getExe pkgs.python3} -I -B ${config.services.syncthing.settings.folders.claude.path}/tools/memory-maintenance/${script} ${config.programs.claude-code.settings.autoMemoryDirectory}"; # the tools live next to the memory in the synced folder

            mkMemoryLintHook = tool: {
              type = "command";

              command = "${mkMemoryToolCommand "lint.py"} --hook";

              "if" = "${tool}(/${config.programs.claude-code.settings.autoMemoryDirectory}/**)"; # a leading `//` marks an absolute path in permission rules
            };
          in {
            PreToolUse = [
              {hooks = map mkMemoryLintHook ["Edit" "Write"];} # refuses a new feedback file

              # holds a call until the cards it needs are read since the last compaction, and a push, deploy or change on github until it quotes the user's go
              {
                hooks = [
                  {
                    type = "command";

                    command = mkMemoryToolCommand "gate.py";
                  }
                ];
              }
            ];

            PostToolUse = [{hooks = map mkMemoryLintHook ["Edit" "Write"];}]; # reports lint problems back to claude
          })

          # hold pushes, deploys, deletions, restarts and bulk copies until a second model finds a go for them in the conversation
          {
            PreToolUse = [
              {
                matcher = "Bash";

                hooks = [
                  {
                    type = "command";

                    command = "${lib.getExe pkgs.python3} -I -B ${config.services.syncthing.settings.folders.claude.path}/tools/action-checker/check.py ${config.sops.secrets."apps/claude-code-action-checker/cliproxyapi-inference-key".path}";
                  }
                ];
              }
            ];
          }

          # wrap the turn up before the 5h or 7d quota runs out, with a compaction when the prompt cache expires before the reset
          (let
            quotaWrapUpHook = {
              type = "command";

              command = lib.getExe pkgs.claude-code-quota-wrap-up;
            };
          in {
            UserPromptSubmit = [{hooks = [quotaWrapUpHook];}];
            PreToolUse = [{hooks = [quotaWrapUpHook];}];
          })

          # keep a session's uncommitted changes in a repository's main checkout to a hotfix that doesn't touch files others are changing; larger work goes into a worktree
          (let
            checkoutClaimsHook = {
              type = "command";

              command = lib.getExe pkgs.claude-code-checkout-claims;
            };

            # a command's own changes show up as files it leaves dirty
            commandClaims = {
              matcher = "Bash";

              hooks = [checkoutClaimsHook];
            };
          in {
            PreToolUse = [
              {
                matcher = "Bash|Edit|NotebookEdit|Write";

                hooks = [checkoutClaimsHook];
              }
            ];

            PostToolUse = [commandClaims];
            PostToolUseFailure = [commandClaims];
          })
        ];

        permissions.deny = [
          # subagents aren't worth the quota they consume
          # keep-sorted start
          "Agent"
          "Workflow"
          # keep-sorted end

          # rarely needed tools whose definitions go into every request; `Artifact` alone is ~12k tokens
          # keep-sorted start
          "Artifact"
          "ReportFindings"
          # keep-sorted end
        ];

        # keep unused skills out of the listing every session sends to the model
        skillOverrides = {
          # keep-sorted start by_regex=\w.*
          "anthropic-skills:artifact-emulator" = "off"; # works only in cloud sessions
          "anthropic-skills:built-in-browser" = "off";
          "anthropic-skills:chrome-browser" = "off";
          "anthropic-skills:computer-use" = "off";
          "anthropic-skills:deep-research" = "off";
          "anthropic-skills:docs" = "off";
          "anthropic-skills:docx" = "off";
          "anthropic-skills:google-workspace" = "off";
          "anthropic-skills:pdf" = "off";
          "anthropic-skills:pptx" = "off";
          "anthropic-skills:xlsx" = "off";
          artifact-capabilities = "off";
          artifact-design = "off";
          artifact-diagramming = "off";
          auto-mode-setup = "off"; # disable the prompt to teach auto mode about the environment
          claude-api = "off"; # triggers on any mention of claude models or limits and leaves ~27k tokens of api docs in the context
          claude-in-chrome = "off"; # the browser is driven through playwright
          code-review = "user-invocable-only";
          dataviz = "off";
          fewer-permission-prompts = "off";
          init = "off";
          keybindings-help = "off";
          plugin-authoring = "off";
          run = "off";
          schedule = "off";
          security-review = "off";
          simplify = "off";
          update-config = "off"; # claude settings come from this file, `settings.json` is overwritten on activation
          # keep-sorted end
        };
      };
    };
  };

  services.syncthing.settings.folders = lib.mkMerge [
    (lib.mapAttrs (name: path: {
        inherit path;

        devices = [
          # keep-sorted start
          "hilonix"
          "lelonix"
          # keep-sorted end

          # always-on relay between devices; only holds the encrypted data
          {
            name = "se0";

            encryptionPasswordFile = config.sops.secrets."apps/syncthing/folders/${name}/encryption-password".path;
          }
        ];
      }) {
        claude = "${config.xdg.userDirs.documents}/claude";

        claude-memory = "${config.xdg.userDirs.documents}/claude/memory"; # a folder of its own to share the memory with the hermes agent of agentbox-hilorioze, without the sessions around it
      })

    {claude-memory.devices = ["agentbox-hilorioze"];} # receives it read-only, from se0 too while the desktops are off
  ];

  home = let
    settingsPath = "${config.programs.claude-code.configDir}/settings.json";
  in {
    packages = [pkgs.claude-history]; # `/resume` shows only what came after the last compaction

    file = let
      inherit (config.services.syncthing.settings) folders;

      syncedPath = folders.claude.path;
    in
      {
        ${settingsPath}.enable = false; # keep the generated settings source without linking an immutable user config

        "${config.programs.claude-code.configDir}/projects".source = config.lib.file.mkOutOfStoreSymlink "${syncedPath}/projects";

        "${config.home.homeDirectory}/projects/nixos-dotfiles/CLAUDE.local.md".source = config.lib.file.mkOutOfStoreSymlink "${folders.claude-memory.path}/projects/nixos-dotfiles/nixos-dotfiles.md";

        "${syncedPath}/.stignore".text = lib.concatLines [
          "/memory" # synced as a folder of its own
          "/projects/-tmp*" # sessions started in `/tmp` are throwaway
        ];
      }
      # share user skills and session history, with the rewind checkpoints, plans, tasks and hook env a resumed session needs
      // lib.genAttrs' [
        # keep-sorted start
        "file-history"
        "plans"
        "projects"
        "session-env"
        "skills"
        "tasks"
        # keep-sorted end
      ] (name: lib.nameValuePair "${gatewayConfigDir}/${name}" {source = config.lib.file.mkOutOfStoreSymlink "${config.programs.claude-code.configDir}/${name}";});

    activation = {
      writeClaudeCodeConfig = let
        mergeSettingsFilter = lib.escapeShellArg ''
          (
            .[0]
            # keep only settings managed dynamically by claude
            | with_entries(select(.key | IN("model", "modelSettings")))
          )
          # apply the declarative settings with higher priority
          * .[1]
        '';

        # `/login` signs in to the gateway only; its status line comes with the gateway's managed settings
        gatewaySettings = pkgs.runCommand "claude-code-gateway-settings.json" {} ''
          ${lib.getExe pkgs.jq} --arg url ${gatewayUrl} '
            del(.statusLine)
            + {
              forceLoginMethod: "gateway",
              forceLoginGatewayUrl: $url,

              # rereading the context weighs more in the codex quota
              modelSettings: {
                # keep-sorted start
                "codex/gpt-6.1-sol": {autoCompactWindow: 272000},
                "codex/gpt-6.3-astra": {autoCompactWindow: 272000}
                # keep-sorted end
              }
            }
          ' ${config.home.file.${settingsPath}.source} >$out
        '';
      in
        # the gateway's config dir keeps a settings file of its own: `/model` saves the pick as the default for new sessions, and native sessions can't run a gateway model
        lib.hm.dag.entryAfter ["linkGeneration"] (lib.concatMapAttrsStringSep "\n" (configFile: settingsFile: ''
            if [[ -s ${lib.escapeShellArg configFile} ]]; then
              run ${pkgs.runtimeShell} -c '${lib.getExe pkgs.jq} --slurp "$1" $2 $3 | ${lib.getExe' pkgs.moreutils "sponge"} $2' -- ${mergeSettingsFilter} ${lib.escapeShellArgs [configFile settingsFile]}
            else
              run ${lib.getExe' pkgs.coreutils "install"} -D --mode=600 ${lib.escapeShellArgs [settingsFile configFile]}
            fi
          '') {
            ${settingsPath} = config.home.file.${settingsPath}.source;
            "${gatewayConfigDir}/settings.json" = gatewaySettings;
          });

      # these are only read from the global config, which claude itself keeps writing
      writeClaudeCodeGlobalConfig = let
        globalConfig = pkgs.writeText "claude-code-global-config.json" (builtins.toJSON {
          autoConnectIde = true;

          lspRecommendationDisabled = true; # the lsp plugin recommendation ignores `lspServers`

          hasSeenAutoModeOutsideReadPrompt = true; # skip the one-time auto mode prompt on reads outside the working directories

          messageIdleNotifThresholdMs = 0; # notify as soon as a turn ends instead of after a minute of idling
        });
      in
        lib.hm.dag.entryAfter ["linkGeneration"] ''
          config_file=${lib.escapeShellArg "${config.home.homeDirectory}/.claude.json"}
          global_config_file=${lib.escapeShellArg globalConfig}

          if [[ -s $config_file ]]; then
            run ${pkgs.runtimeShell} -c '${lib.getExe pkgs.jq} --slurp ".[0] * .[1]" $1 $2 | ${lib.getExe' pkgs.moreutils "sponge"} $1' -- $config_file $global_config_file
          else
            run ${lib.getExe' pkgs.coreutils "install"} -D --mode=600 $global_config_file $config_file
          fi
        '';

      # gateway sessions share the native global config (trust, `/config`, onboarding); not `home.file`: claude follows one symlink hop when writing, and home-manager's link leads into the read-only store
      linkClaudeCodeGatewayGlobalConfig = lib.hm.dag.entryAfter ["linkGeneration"] ''
        run ${lib.getExe' pkgs.coreutils "ln"} --symbolic --force --no-target-directory ${lib.escapeShellArg "${config.home.homeDirectory}/.claude.json"} ${lib.escapeShellArg "${gatewayConfigDir}/.claude.json"}
      '';
    };
  };

  systemd.user = {
    # keep drafts and scratchpads across a weekly quota reset
    tmpfiles.rules = [
      # keep-sorted start
      "d ${draftDir} 0700 - - 14d"
      "e ${tmpDir} - - - 14d"
      # keep-sorted end
    ];

    timers = {
      # a lease on the inhibitor, renewed by every prompt and tool call; Esc interrupts a turn without any hook and keeps `idle_prompt` from coming, so only the lease releases it then
      "claude-inhibit@" = {
        Unit = {
          Description = "Claude sleep inhibitor lease";

          # brings the inhibitor up and goes down with it, whatever stops it
          BindsTo = ["claude-inhibit@%i.service"];
          After = ["claude-inhibit@%i.service"]; # with the ordering the lease is never active without the inhibitor

          StartLimitIntervalSec = 0; # parallel tool calls restart the lease faster than the default 5 starts per 10s allow, failing the hook
        };

        Timer = {
          OnActiveSec = "15min"; # a foreground command runs up to 10min without any hook

          Unit = "claude-inhibit-expired@%i.target";
        };
      };

      claude-worktree-cleanup = {
        Install.WantedBy = ["timers.target"];

        Timer.OnCalendar = "hourly";
      };
    };

    # stops the inhibitor once the lease runs out
    targets."claude-inhibit-expired@".Unit = {
      Description = "Claude sleep inhibitor lease expired";

      Conflicts = ["claude-inhibit@%i.service"];

      StopWhenUnneeded = true; # otherwise it stays active after the lease runs out, until the next turn of that claude process or for good once it exits
    };

    services = {
      # held by the claude hooks for the claude process given as the instance; `waitpid` also releases it when that process dies mid-turn
      "claude-inhibit@" = {
        Unit.Description = "Claude sleep inhibitor";

        Service.ExecStart = "${lib.getExe' pkgs.kdePackages.kde-cli-tools "kde-inhibit"} --power --screenSaver ${lib.getExe' pkgs.util-linux "waitpid"} %i"; # `--power` blocks suspend, `--screenSaver` dimming and turning the displays off
      };

      # remove merged worktrees under `~/projects` once only regenerated caches remain and no process works in them
      claude-worktree-cleanup.Service = {
        Type = "oneshot";

        ExecStart = "${lib.getExe pkgs.claude-code-worktree-cleanup} ${config.home.homeDirectory}/projects";
      };

      # commit every change of the memory and its tools, whoever makes it, and trade the histories between hosts as git bundles; syncthing would corrupt a shared repository
      claude-memory-history = {
        Install.WantedBy = ["default.target"];

        Unit.Description = "Claude memory history";

        Service = let
          syncedPath = config.services.syncthing.settings.folders.claude.path;
        in {
          StateDirectory = "claude-memory-history"; # the repository

          Environment = [
            "GIT_DIR=%S/claude-memory-history"
            "GIT_WORK_TREE=${syncedPath}"

            "GIT_CONFIG_GLOBAL=/dev/null" # skip commit signing and the hooks

            "GIT_AUTHOR_NAME=%l"
            "GIT_COMMITTER_NAME=%l"
            "EMAIL=%u@%l"
          ];

          ExecStart = let
            memoryHistory = pkgs.writers.writePython3 "claude-memory-history" {
              makeWrapperArgs = [
                "--prefix PATH : ${lib.makeBinPath (with pkgs; [
                  # keep-sorted start
                  git
                  inotify-tools
                  # keep-sorted end
                ])}"
              ];

              doCheck = false; # treefmt already lints the script with ruff
            } (builtins.readFile ./claude-memory-history.py);
          in "${memoryHistory} ${syncedPath} ${syncedPath}/memory-history %t/claude-memory-history";

          KillMode = "mixed"; # let it finish the running git command and export the last changes

          Restart = "always";
          RestartSec = 2;
        };
      };

      # swap the claude.ai login of remote control requests for the remote control account's
      claude-remote-control-proxy = {
        Install.WantedBy = ["default.target"];

        Unit.Description = "Claude remote control account proxy";

        Service = {
          StateDirectory = "claude-remote-control-proxy"; # mitmproxy generates its ca here

          # the gateway hands out the remote control account's login that cliproxyapi keeps
          Environment = [
            "CLAUDE_CODE_GATEWAY_TOKEN_PATH=${config.sops.secrets."apps/claude-remote-control-proxy/claude-code-gateway-token".path}"
            "CLAUDE_CODE_GATEWAY_URL=${gatewayUrl}"

            "PYTHONPATH=${pkgs.python3Packages.makePythonPath [pkgs.claude-account-profile]}"
          ];

          ExecStart = "${lib.getExe' pkgs.mitmproxy "mitmdump"} --quiet --listen-host 127.0.0.1 --listen-port ${toString remoteControlProxyPort} --set confdir=\${STATE_DIRECTORY} --allow-hosts '^api\\\\.anthropic\\\\.com:443$' --scripts ${./claude-remote-control-proxy.py}";

          Restart = "always";
          RestartSec = 2;
        };
      };
    };
  };
}
