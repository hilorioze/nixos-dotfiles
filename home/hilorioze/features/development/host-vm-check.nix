{config, ...}: {
  # `host-vm-check@nixos-dotfiles`, a classic token that reads packages; fine-grained ones can't read the container registry
  sops.secrets."apps/host-vm-check/ghcr/access-token".path = "${config.xdg.configHome}/host-vm-check/ghcr-access-token";
}
