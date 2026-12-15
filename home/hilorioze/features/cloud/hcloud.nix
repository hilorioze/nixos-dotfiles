{
  # keep-sorted start
  config,
  pkgs,
  # keep-sorted end
  ...
}: {
  sops = {
    secrets."credentials/hetzner/cloud/token" = {};

    templates."apps/hcloud/cli.toml" = {
      content = ''
        active_context = "default"

        [[contexts]]
        name = "default"

        token = "${config.sops.placeholder."credentials/hetzner/cloud/token"}"
      '';

      path = "${config.xdg.configHome}/hcloud/cli.toml";
    };
  };

  home.packages = [pkgs.hcloud];
}
