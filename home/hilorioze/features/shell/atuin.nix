{config, ...}: {
  sops.secrets."apps/atuin/encryption-key" = {};

  programs.atuin = {
    enable = true;

    daemon.enable = true; # sync independently of active shells

    settings = {
      key_path = config.sops.secrets."apps/atuin/encryption-key".path;

      daemon.sync_frequency = 10; # keep cross-host history responsive; 5 minutes is too long

      enter_accept = true; # enter immediately executes the selected command from history rather than returning it for editing

      ai.enabled = false;
    };
  };

  # the encryption key comes from sops-nix, which decrypts it a few seconds into the session; started earlier, the daemon fails until the key is there
  systemd.user.services.atuin-daemon.Unit = {
    After = ["sops-nix.service"];
    Wants = ["sops-nix.service"];
  };
}
