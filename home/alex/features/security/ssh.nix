{config, ...}: {
  sops.secrets."credentials/ssh/ed25519/private-key" = {};

  programs.ssh.settings."*".IdentityFile = config.sops.secrets."credentials/ssh/ed25519/private-key".path;
}
