{
  # keep-sorted start
  lib,
  pkgs,
  # keep-sorted end
  ...
}: let
  brightnessctl = "${lib.getExe pkgs.brightnessctl} --device=platform::kbd_backlight";
in {
  systemd.services.keyboard-backlight-off = {
    wantedBy = ["displays-off.target"];

    partOf = ["displays-off.target"]; # displays turning on bring the brightness back

    after = ["systemd-backlight@leds:platform::kbd_backlight.service"]; # on shutdown the brightness comes back before systemd saves it for the next boot

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;

      ExecStart = "${brightnessctl} --save set 0";
      ExecStop = "${brightnessctl} --restore";
    };
  };
}
