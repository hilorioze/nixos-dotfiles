{
  # keep-sorted start
  config,
  pkgs,
  # keep-sorted end
  ...
}: {
  sops = {
    secrets = {
      # keep-sorted start
      "credentials/oci/fingerprint" = {};
      "credentials/oci/private-key" = {};
      "credentials/oci/tenancy" = {};
      "credentials/oci/user" = {};
      # keep-sorted end
    };

    templates."apps/oci/config".content = ''
      [DEFAULT]
      tenancy=${config.sops.placeholder."credentials/oci/tenancy"}
      user=${config.sops.placeholder."credentials/oci/user"}

      fingerprint=${config.sops.placeholder."credentials/oci/fingerprint"}
      key_file=${config.sops.secrets."credentials/oci/private-key".path}

      region=eu-frankfurt-1
    '';
  };

  home = {
    packages = [pkgs.oci-cli];

    sessionVariables.OCI_CLI_CONFIG_FILE = config.sops.templates."apps/oci/config".path; # oci checks the symlink mode with `lstat`; point at the rendered file
  };
}
