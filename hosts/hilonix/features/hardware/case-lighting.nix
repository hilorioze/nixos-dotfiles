{
  # keep-sorted start
  lib,
  pkgs,
  # keep-sorted end
  ...
}: let
  controllerVendorId = "0b05";
  controllerProductId = "19af";

  setCaseLighting = lighting: "${lib.getExe pkgs.liquidctl} --vendor ${controllerVendorId} --product ${controllerProductId} set sync color ${lighting}";
in {
  services.udev.extraRules = ''
    SUBSYSTEM=="hidraw", ENV{ID_VENDOR_ID}=="${controllerVendorId}", ENV{ID_MODEL_ID}=="${controllerProductId}", SYMLINK+="case-lighting"
  '';

  systemd.services = let
    controllerConnected.unitConfig.ConditionPathExists = "/dev/case-lighting"; # a display change without the controller has nothing to light
  in {
    case-lighting = lib.mkMerge [
      controllerConnected

      {
        wantedBy = ["displays-on.target"];

        serviceConfig = {
          Type = "oneshot";

          ExecStart = setCaseLighting "static 002020"; # the controller has no brightness setting, so the color itself is dimmed: this is `00ffff` at 1/8
        };
      }
    ];

    case-lighting-off = lib.mkMerge [
      controllerConnected

      {
        wantedBy = ["displays-off.target"];

        after = ["case-lighting.service"]; # a turn-on that is still running finishes first, so the case ends up dark

        serviceConfig = {
          Type = "oneshot";

          ExecStart = setCaseLighting "off";
        };
      }
    ];
  };
}
