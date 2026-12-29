{
  # keep-sorted start
  inputs,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  imports = [inputs.sops-nix.nixosModules.sops];

  sops = {
    package = pkgs.sops-install-secrets;

    age = {
      keyFile = "/etc/sops/age/keys.txt";
      sshKeyPaths = [];
    };
    gnupg.sshKeyPaths = [];

    defaultSopsFile = lib.mkDefault ../../secrets.yaml;
  };
}
