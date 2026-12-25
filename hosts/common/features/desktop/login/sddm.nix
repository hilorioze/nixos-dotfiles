{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  environment.systemPackages = [config.stylix.cursor.package];

  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;

    settings.Theme = {
      CursorTheme = config.stylix.cursor.name;
      CursorSize = toString config.stylix.cursor.size;
    };
  };

  system.activationScripts.installSddmInputConfig = let
    sddmHome = config.users.users.sddm.home;

    kcminputConfig = pkgs.writeText "sddm-kcminputrc" ''
      [Keyboard]
      RepeatDelay=200
      RepeatRate=50.0

      [Libinput][11944][8707][Wings Tech Xtrfy M4]
      Enabled=true
      PointerAccelerationProfile=1

      [Libinput][9639][64146][Xtrfy Xtrfy Wireless Mouse]
      Enabled=true
      PointerAccelerationProfile=1

      [Libinput][9639][64153][Xtrfy Xtrfy Wireless Receiver]
      Enabled=true
      PointerAccelerationProfile=1
    '';
  in {
    deps = ["users"];

    text = ''
      ${lib.getExe' pkgs.coreutils "install"} \
        --directory \
        --mode=0755 \
        --owner=sddm --group=sddm \
        ${sddmHome}/.config

      ${lib.getExe' pkgs.coreutils "install"} \
        --mode=0644 \
        --owner=sddm --group=sddm \
        ${kcminputConfig} \
        ${sddmHome}/.config/kcminputrc
    '';
  };
}
