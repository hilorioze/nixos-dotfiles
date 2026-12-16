{lib, ...}: let
  trustedDeviceType =
    with lib;
    with types;
      submodule (_: {
        options = {
          name = mkOption {
            type = str;
          };

          type = mkOption {
            type = str;
          };

          protocolVersion = mkOption {
            type = int;
          };

          certificate = mkOption {
            type = str;
          };
        };
      });

  trustedDevicesType = with lib.types; attrsOf trustedDeviceType;
in
  with lib; {
    options.services.kdeconnect.trustedDevices = mkOption {
      type = trustedDevicesType;

      default = {};
    };
  }
