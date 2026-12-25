{lib, ...}: {
  options.services.kdeconnect.trustedDevices = lib.mkOption {
    type = with lib.types;
      attrsOf (submodule {
        options = {
          name = lib.mkOption {
            type = str;
          };

          type = lib.mkOption {
            type = str;
          };

          certificate = lib.mkOption {
            type = str;
          };
        };
      });

    default = {};
  };
}
