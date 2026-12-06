{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  sops.secrets."credentials/ssh/fido2/private-key" = {};

  programs.ssh = {
    settings = {
      "*".IdentityFile = config.sops.secrets."credentials/ssh/fido2/private-key".path; # offer the fido2 key before ssh-tpm-agent's tpm key, which `deployer` accepts without a touch

      "Match user agent".IdentityAgent = "\${XDG_RUNTIME_DIR}/ssh-tpm-agent.sock"; # log in as `agent` with its tpm key in any session
    };

    # use direct fido2 signing in tty sessions so ssh can read the pin from the tty
    extraConfig = ''
      Match exec "test -z \"$DISPLAY$WAYLAND_DISPLAY\""
        IdentityAgent none
    '';
  };

  services = {
    ssh-agent.enable = true;

    ssh-tpm-agent.enable = true;
  };

  systemd.user.services = {
    ssh-agent.Service.Environment = let
      sshAskpass = pkgs.writeShellScript "ssh-askpass" ''
        # suppress openssh's initial "confirm user presence" dialog while keeping its askpass process alive until the pin prompt
        if [[ ''${SSH_ASKPASS_PROMPT-} == none ]]; then
          exec ${lib.getExe' pkgs.coreutils "sleep"} infinity
        fi

        exec ${lib.getExe' pkgs.systemd "systemd-run"} \
          --user \
          --pipe \
          --collect \
          ${lib.getExe pkgs.kdePackages.ksshaskpass} "$@"
      '';
    in [
      "SSH_ASKPASS=${sshAskpass}"

      "SSH_ASKPASS_REQUIRE=force" # force askpass past openssh's `$DISPLAY`/`$WAYLAND_DISPLAY` gate
    ];

    ssh-agent-load-keys = {
      Install.WantedBy = ["ssh-agent.service"];

      Unit = {
        After = [
          # keep-sorted start
          "sops-nix.service"
          "ssh-agent.service"
          # keep-sorted end
        ];
        Wants = [
          # keep-sorted start
          "sops-nix.service"
          "ssh-agent.service"
          # keep-sorted end
        ];

        PartOf = ["ssh-agent.service"];
      };

      Service = {
        Type = "oneshot";

        RemainAfterExit = true;

        Environment = "SSH_AUTH_SOCK=%t/${config.services.ssh-agent.socket}";

        ExecStart = "${lib.getExe' pkgs.openssh "ssh-add"} ${config.sops.secrets."credentials/ssh/fido2/private-key".path}";
      };
    };
  };
}
