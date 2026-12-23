{pkgs, ...}: {
  sops = {
    age.plugins = [pkgs.age-plugin-tpm];

    defaultSopsFile = ../../secrets.yaml;
  };
}
