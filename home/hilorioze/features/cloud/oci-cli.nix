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
      "credentials/oci/eu-frankfurt-1/fingerprint" = {};
      "credentials/oci/eu-frankfurt-1/private-key" = {};
      "credentials/oci/eu-frankfurt-1/tenancy" = {};
      "credentials/oci/eu-frankfurt-1/user" = {};
      "credentials/oci/eu-stockholm-1/fingerprint" = {};
      "credentials/oci/eu-stockholm-1/private-key" = {};
      "credentials/oci/eu-stockholm-1/tenancy" = {};
      "credentials/oci/eu-stockholm-1/user" = {};
      # keep-sorted end
    };

    # a tenancy never changes its home region; no `[DEFAULT]`, so every command names the tenancy it acts on
    templates."apps/oci/config".content = ''
      [eu-frankfurt-1]
      tenancy=${config.sops.placeholder."credentials/oci/eu-frankfurt-1/tenancy"}
      user=${config.sops.placeholder."credentials/oci/eu-frankfurt-1/user"}

      fingerprint=${config.sops.placeholder."credentials/oci/eu-frankfurt-1/fingerprint"}
      key_file=${config.sops.secrets."credentials/oci/eu-frankfurt-1/private-key".path}

      region=eu-frankfurt-1

      [eu-stockholm-1]
      tenancy=${config.sops.placeholder."credentials/oci/eu-stockholm-1/tenancy"}
      user=${config.sops.placeholder."credentials/oci/eu-stockholm-1/user"}

      fingerprint=${config.sops.placeholder."credentials/oci/eu-stockholm-1/fingerprint"}
      key_file=${config.sops.secrets."credentials/oci/eu-stockholm-1/private-key".path}

      region=eu-stockholm-1
    '';
  };

  home = {
    packages = [pkgs.oci-cli];

    sessionVariables.OCI_CLI_CONFIG_FILE = config.sops.templates."apps/oci/config".path; # oci checks the symlink mode with `lstat`; point at the rendered file
  };
}
