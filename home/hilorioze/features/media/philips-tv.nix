{config, ...}: {
  sops = {
    secrets = {
      # keep-sorted start
      "credentials/philips-tv/auth-key" = {};
      "credentials/philips-tv/device-id" = {};
      # keep-sorted end
    };

    # digest login of the upstairs tv's jointspace api (`https://<tv>:1926/6`)
    templates."apps/philips-tv/credentials.json" = {
      content = builtins.toJSON {
        id = config.sops.placeholder."credentials/philips-tv/device-id";

        key = config.sops.placeholder."credentials/philips-tv/auth-key";
      };

      path = "${config.xdg.configHome}/philips-tv/credentials.json";
    };
  };
}
