{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  programs.vscode = {
    enable = true;

    # stable's recipe still removes the bundled ripgrep from a path 1.144.0 no longer has and fails to build
    package =
      (pkgs.unstablePkgs.vscode.override {
        commandLineArgs = "--password-store=gnome-libsecret"; # kwallet is disabled; keep the encryption key of saved logins in keepassxc
      }).overrideAttrs (oldAttrs: {
        # append nil to `PATH`, so a devenv's own nil comes first
        preFixup =
          oldAttrs.preFixup
          + ''
            gappsWrapperArgs+=(--suffix PATH : ${lib.makeBinPath [pkgs.nil]})
          '';
      });

    mutableExtensionsDir = false;

    profiles.default = {
      enableUpdateCheck = false;

      enableExtensionUpdateCheck = false;

      extensions =
        (with pkgs.vscode-extensions; [
          # keep-sorted start
          charliermarsh.ruff
          davidanson.vscode-markdownlint
          eamodio.gitlens
          editorconfig.editorconfig
          github.codespaces
          github.vscode-github-actions
          github.vscode-pull-request-github
          jnoortheen.nix-ide
          mkhl.direnv
          ms-python.debugpy
          ms-python.python
          ms-python.vscode-pylance
          ms-vscode-remote.remote-containers
          ms-vscode.cmake-tools
          ms-vscode.cpptools
          pkief.material-icon-theme
          redhat.java
          redhat.vscode-yaml
          ritwickdey.liveserver
          rust-lang.rust-analyzer
          vadimcn.vscode-lldb
          vscjava.vscode-gradle
          wakatime.vscode-wakatime
          # keep-sorted end
        ])
        ++ (with pkgs.unstablePkgs.vscode-extensions; [
          # keep-sorted start
          anthropic.claude-code # follows the claude-code version
          ms-python.vscode-python-envs # stable bundles the windows arm64 `pet.exe` instead of the linux `pet`
          # keep-sorted end
        ])
        ++ (with pkgs.vscode-marketplace; [
          # keep-sorted start
          barsikus007.nix-injection # highlights strings after `/* <language> */` and nvim-treesitter's automatic injections
          opentofu.vscode-opentofu
          tombi-toml.tombi # formats toml by the project's `tombi.toml`
          # keep-sorted end
        ]);

      keybindings = [
        {
          key = "ctrl+shift+v";

          command = "editor.action.pasteAsText";

          when = "editorTextFocus && !editorReadonly";
        }
      ];

      userSettings = {
        "editor.wordWrap" = "on";

        "editor.mouseWheelZoom" = true;
        "terminal.integrated.mouseWheelZoom" = true;

        "editor.formatOnSave" = true;
        "files.autoSave" = "onFocusChange"; # not `afterDelay`: vscode skips format on save for those saves

        "git.openRepositoryInParentFolders" = "never"; # never open a repository in parent folders of workspaces or open files

        "git.detectWorktrees" = true;

        "git.confirmSync" = false; # disable the boring confirmation dialog on every push

        "githubPullRequests.createOnPublishBranch" = "never";

        "terminal.integrated.stickyScroll.enabled" = false; # disable the weird-looking and obstructive block in the terminal header
        "terminal.integrated.env.linux".EDITOR = "${lib.getExe config.programs.vscode.package} --wait";

        "window.zoomLevel" = -1; # set default zoom level to 80% (actually 83%)

        "workbench.startupEditor" = "none"; # don't show the welcome page on startup
        "workbench.iconTheme" = "material-icon-theme";

        "security.workspace.trust.enabled" = false; # disable workspace trust prompts

        "nix.enableLanguageServer" = true;
        "nix.serverPath" = "nil";
        "nix.serverSettings".nil = {
          formatting.command = ["treefmt" "--stdin" "stdin.nix"]; # format with the devenv's `treefmt`; nil pipes only the content, and treefmt picks formatters by the `--stdin` path

          nix.flake.autoArchive = true; # fetch missing flake inputs without asking
        };

        # run home-manager's `claude` instead of the bundled binary
        "claudeCode.claudeProcessWrapper" = pkgs.writeShellScript "claude-vscode-wrapper" ''
          shift # drop the bundled binary's path, which the extension passes first

          exec ${lib.getExe config.programs.claude-code.finalPackage} "$@"
        '';

        "claudeCode.preferredLocation" = "panel"; # keep explicit because the extension writes it on every open in a panel, and vscode only skips the write into this read-only file when the value is already there

        # the hosts run podman instead of docker
        "dev.containers.dockerPath" = "podman";
        "dev.containers.dockerComposePath" = lib.getExe pkgs.podman-compose;

        "C_Cpp.clang_format_fallbackStyle" = "none"; # leave code without a `.clang-format` as is instead of reformatting it into the visual studio style

        "extensions.ignoreRecommendations" = true; # extensions come only from nix, so their install buttons can't work

        "update.showReleaseNotes" = false;

        "telemetry.telemetryLevel" = "off";
      };
    };
  };

  home = {
    sessionVariables.EDITOR = "${lib.getExe config.programs.vscode.package} --wait";

    activation.disableVscodeAutofetchPrompt = let
      globalStorageDir = "${config.xdg.configHome}/Code/User/globalStorage";
    in
      lib.hm.dag.entryAfter ["writeBoundary"] ''
        run ${lib.getExe' pkgs.coreutils "mkdir"} --parents ${globalStorageDir}

        # mark the autofetch prompt as already answered
        run ${lib.getExe pkgs.sqlite} -cmd '.timeout 5000' ${globalStorageDir}/state.vscdb \
          "BEGIN;" \
          "CREATE TABLE IF NOT EXISTS ItemTable (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB);" \
          "INSERT OR IGNORE INTO ItemTable (key, value) VALUES ('vscode.git', '{}');" \
          "UPDATE ItemTable SET value = json_set(value, '$.\"autofetch.didInformUser\"', json('true')) WHERE key = 'vscode.git';" \
          "COMMIT;"
      '';
  };

  xdg.mimeApps.defaultApplications = lib.genAttrs [
    # keep-sorted start
    "application/json"
    "application/sql"
    "application/toml"
    "application/x-docbook+xml"
    "application/x-perl"
    "application/x-php"
    "application/x-ruby"
    "application/x-shellscript"
    "application/x-yaml"
    "application/xml" # also takes `*.ts` and `*.tsx` from browsers: shared-mime-info detects them as xml subtypes (lol)
    "application/yaml"
    "text/css"
    "text/csv"
    "text/javascript"
    "text/markdown"
    "text/plain"
    "text/tab-separated-values"
    "text/x-c++hdr"
    "text/x-c++src"
    "text/x-chdr"
    "text/x-cmake"
    "text/x-csrc"
    "text/x-java"
    "text/x-log"
    "text/x-makefile"
    "text/x-meson"
    "text/x-patch"
    "text/x-python"
    "text/x-readme"
    # keep-sorted end
  ] (_: "code.desktop");
}
