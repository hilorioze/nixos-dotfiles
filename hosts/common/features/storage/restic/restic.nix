{config, ...}: {
  sops = {
    secrets = {
      # keep-sorted start
      "credentials/restic/encryption-password" = {};
      "credentials/restic/password" = {};
      # keep-sorted end
    };

    templates."services/restic/credentials.env".content = ''
      RESTIC_REST_USERNAME=${config.networking.hostName}
      RESTIC_REST_PASSWORD=${config.sops.placeholder."credentials/restic/password"}
    '';
  };

  services.restic.backups.system = {
    repository = "rest:https://restic.${config.networking.domain}/${config.networking.hostName}/";
    initialize = true;

    environmentFile = config.sops.templates."services/restic/credentials.env".path;

    passwordFile = config.sops.secrets."credentials/restic/encryption-password".path;

    extraBackupArgs = ["--retry-lock=1h"]; # the server prunes the repository under an exclusive lock

    timerConfig = {
      OnCalendar = "daily";
      RandomizedDelaySec = "1h";

      Persistent = true;
    };
  };
}
