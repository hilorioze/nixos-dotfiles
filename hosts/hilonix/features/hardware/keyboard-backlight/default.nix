{
  # keep-sorted start
  lib,
  pkgs,
  # keep-sorted end
  ...
}: let
  keyboardBacklightControl = pkgs.writers.writePython3 "keyboard-backlight-control" {
    doCheck = false; # treefmt already lints the script with ruff
  } (builtins.readFile ./keyboard-backlight-control.py);

  keyboardBacklightColor = "00ffff";
in {
  services.udev.extraRules = ''
    SUBSYSTEM=="hidraw", ENV{ID_VENDOR_ID}=="1532", ENV{ID_MODEL_ID}=="025e", ENV{ID_USB_INTERFACE_NUM}=="02", SYMLINK+="keyboard-backlight", TAG+="systemd", ENV{SYSTEMD_WANTS}+="keyboard-backlight-store.service"
  '';

  systemd.services = let
    keyboardConnected.unitConfig.ConditionPathExists = "/dev/keyboard-backlight"; # a display change with the keyboard unplugged has nothing to light
  in {
    # the keyboard keeps the static effect and the brightness in its own memory and starts with them; set them once per connection
    keyboard-backlight-store.serviceConfig = {
      Type = "oneshot";

      ExecStart = "${keyboardBacklightControl} store --color ${keyboardBacklightColor} --brightness 122"; # out of 255
    };

    keyboard-backlight = lib.mkMerge [
      keyboardConnected

      {
        wantedBy = ["displays-on.target"];

        partOf = ["displays-on.target"]; # displays turning off stop the frames

        serviceConfig.ExecStart = "${keyboardBacklightControl} show --color ${keyboardBacklightColor} --repeat-interval 1"; # custom frames stay in the keyboard's ram, so repeating them doesn't wear its flash
      }
    ];

    keyboard-backlight-off = lib.mkMerge [
      keyboardConnected

      {
        wantedBy = ["displays-off.target"];

        after = ["keyboard-backlight.service"]; # the frames stop before the black one, so the keyboard ends up dark

        serviceConfig = {
          Type = "oneshot";

          ExecStart = "${keyboardBacklightControl} show --color 000000";
        };
      }
    ];
  };
}
