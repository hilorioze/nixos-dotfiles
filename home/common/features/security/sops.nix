{
  # keep-sorted start
  config,
  inputs,
  pkgs,
  # keep-sorted end
  ...
}: {
  imports = [inputs.sops-nix.homeManagerModules.sops];

  sops = {
    package = pkgs.sops-install-secrets;

    age.keyFile = "${config.home.homeDirectory}/.config/sops/age/keys.txt";
  };
}
