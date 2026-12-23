{
  # keep-sorted start
  config,
  inputs,
  pkgs,
  # keep-sorted end
  ...
}: {
  packages = with pkgs; [
    # keep-sorted start
    age # ships age-plugin-tag; required to encrypt to `age1tag1` recipients
    sops
    # keep-sorted end

    (callPackage ./packages/deploy-rs-guard {})
    (callPackage ./packages/host-vm-check {})

    (linkFarm "hermes-plugin-imports" {
      "share/hermes-agent" = let
        inherit (builtins.fromJSON (builtins.readFile ./flake.lock)) nodes root;
      in
        (pkgs.extend (import ./overlays/hermes-agent/source.nix (builtins.fetchTree nodes.${nodes.${root}.inputs.hermes-agent}.locked))).hermes-agent-source;
    })

    (linkFarm "nixos-test-driver-imports" {
      "share/nixos-test-driver" = "${pkgs.path}/nixos/lib/test-driver/src";
    })
  ];

  languages = {
    # keep-sorted start block=yes newline_separated=yes
    nix = {
      enable = true;

      lsp.package = pkgs.nil;
    };

    opentofu = {
      enable = true;

      package = pkgs.opentofu.withPlugins (plugins: [plugins.cloudflare_cloudflare]);
    };

    python = {
      enable = true;

      package =
        (pkgs.python3.override {
          packageOverrides = final: prev: {
            # flaky on higher core counts, which fails the shell build on ci; drop once https://github.com/NixOS/nixpkgs/pull/584251 reaches unstable
            bumble = prev.bumble.overridePythonAttrs (oldAttrs: {
              disabledTests = oldAttrs.disabledTests ++ ["test_resync_fails_when_the_reset_is_not_answered"];
            });

            # libraries of the scripts in `packages`
            # keep-sorted start
            atomic-file = final.callPackage ./packages/atomic-file {};
            claude-code-rate-limits = final.callPackage ./packages/claude-code-rate-limits {};
            claude-code-status = final.callPackage ./packages/claude-code-status {};
            cliproxyapi-accounts = final.callPackage ./packages/cliproxyapi-accounts {};
            cliproxyapi-format = final.callPackage ./packages/cliproxyapi-format {};
            tailnet-wake = final.callPackage ./packages/tailnet-wake {};
            # keep-sorted end
          };
        }).withPackages (pythonPackages:
          with pythonPackages; [
            # keep-sorted start
            aiohttp
            bleak
            dbus-fast
            dnslib
            firebase-messaging
            httpx
            markdown-it-py
            miniupnpc
            plyvel
            pytapo
            python-telegram-bot
            signify
            virt-firmware
            zeroconf
            # keep-sorted end

            (toPythonModule pkgs.mitmproxy) # use the application's aioquic override from nixpkgs

            # imported by the scripts in `packages`
            # keep-sorted start
            atomic-file
            claude-code-rate-limits
            claude-code-status
            cliproxyapi-accounts
            cliproxyapi-format
            tailnet-wake
            # keep-sorted end
          ]);
    };
    # keep-sorted end
  };

  treefmt = {
    enable = true;

    config.programs = {
      # keep-sorted start block=yes newline_separated=yes
      alejandra = {
        enable = true;

        package = inputs.alejandra.packages.${pkgs.stdenv.hostPlatform.system}.default; # keep until devenv's nixpkgs provides a version with the fix keeping a `/* <language> */` injection marker on the string's line for line-based highlighters like `nix-injection`

        priority = 100;
      };

      biome = {
        enable = true;

        includes = ["*.js"]; # the json files are generated

        formatCommand = "format"; # `check` also applies lint fixes

        settings.formatter = {
          useEditorconfig = true; # biome indents with tabs otherwise

          lineWidth = 320; # long lines are intentional, as in `ruff.toml`; biome allows no more
        };
      };

      deadnix.enable = true;

      keep-sorted.enable = true;

      ruff-check.enable = true;

      ruff-format.enable = true;

      statix.enable = true;

      terraform = {
        enable = true;

        includes = ["*.tofu"]; # missing from the default includes
      };
      # keep-sorted end
    };
  };

  git-hooks.hooks = let
    inherit (import ./shared.nix) ignoredShellcheckRules;
  in {
    # keep-sorted start block=yes newline_separated=yes
    actionlint = {
      enable = true;

      args =
        (map (code: "-ignore=${code}") ignoredShellcheckRules)
        ++ [
          ''-ignore=property \"collect-targets\" is not defined'' # the anchor references `needs.collect-targets`, which exists only in the downstream jobs that reuse it
        ];
    };

    check-merge-conflicts = {
      enable = true;

      fail_fast = true; # abort immediately so treefmt never runs on conflicted files
    };

    # use `.editorconfig` as the single source of truth for generic file normalization
    eclint = {
      enable = true;

      types = ["text"];

      # eclint only processes the first positional path, so let it discover tracked files itself
      pass_filenames = false;

      # eclint does not support `.editorconfig`'s `unset` value
      excludes = ["\\.diff$" "\\.patch$"];

      args = ["-exclude" "**.{diff,patch}"];

      settings.fix = true;
    };

    pre-commit-hook-ensure-sops = {
      enable = true;

      files = "(^|/)secrets\\.yaml$"; # the default `^secrets` matches only the repo root
    };

    pyright.enable = true;

    shellcheck = {
      enable = true;

      args = map (code: "--exclude=${code}") ignoredShellcheckRules;

      # produces false positives on zsh
      excludes = ["\\.zsh$"];
    };

    treefmt = {
      enable = true;

      after = ["check-merge-conflicts"];
    };
    # keep-sorted end
  };

  devcontainer = {
    enable = true;

    settings = {
      # cache `/nix` between rebuilds
      mounts = ["source=devcontainer-nix,target=/nix,type=volume"];

      onCreateCommand = ''sudo sh -c 'printf "accept-flake-config = true\n" >>/etc/nix/nix.conf' '';

      customizations.vscode = {
        extensions = [
          # keep-sorted start
          "EditorConfig.EditorConfig"
          "barsikus007.nix-injection" # highlights strings after `/* <language> */` and nvim-treesitter's automatic injections
          "charliermarsh.ruff"
          "github.vscode-github-actions"
          "jnoortheen.nix-ide"
          "mkhl.direnv"
          "ms-python.python"
          "opentofu.vscode-opentofu"
          "redhat.vscode-yaml"
          # keep-sorted end
        ];

        # without a language server nix-ide only highlights syntax; `nil` comes from `languages.nix.lsp` through direnv
        settings = {
          "nix.enableLanguageServer" = true;
          "nix.serverPath" = "nil";
          "nix.serverSettings".nil = {
            formatting.command = ["treefmt" "--stdin" "stdin.nix"]; # format with the devenv's `treefmt`; nil pipes only the content, and treefmt picks formatters by the `--stdin` path

            nix.flake.autoArchive = true; # fetch missing flake inputs without asking
          };
        };
      };
    };
  };

  # recommend the same extensions when the repository is opened outside the devcontainer
  files.".vscode/extensions.json" = {
    copyMode = "copy"; # tracked in git, where a symlink into the nix store would dangle

    json.recommendations = config.devcontainer.settings.customizations.vscode.extensions;
  };

  # ensure generated files (like `.devcontainer/devcontainer.json`) exist before treefmt runs to prevent race conditions
  tasks."devenv:treefmt:run".after = ["devenv:files"];
}
