{
  # keep-sorted start
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  fonts.packages = [pkgs.terminus_font];

  services.kmscon = {
    enable = true;

    config = {
      gpus = "primary"; # leave the nvidia gpu free to sleep

      font-name = lib.mkForce "Terminus"; # stylix's font loses underscores at small sizes

      xkb-layout = "us,ua";
      xkb-options = "caps:none,grp:caps_toggle,grp:shift_caps_toggle";
    };
  };
}
