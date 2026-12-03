{
  # keep-sorted start
  lib,
  pkgs,
  # keep-sorted end
  ...
}: let
  setCaseLighting = lighting: "${lib.getExe pkgs.liquidctl} --vendor 0b05 --product 19af set sync color ${lighting}";
in {
  systemd.services = {
    case-lighting = {
      wantedBy = ["displays-on.target"];

      serviceConfig = {
        Type = "oneshot";

        ExecStart = setCaseLighting "static 002020"; # the controller has no brightness setting, so the color itself is dimmed: this is `00ffff` at 1/8
      };
    };

    case-lighting-off = {
      wantedBy = ["displays-off.target"];

      after = ["case-lighting.service"]; # a turn-on that is still running finishes first, so the case ends up dark

      serviceConfig = {
        Type = "oneshot";

        ExecStart = setCaseLighting "off";
      };
    };
  };
}
