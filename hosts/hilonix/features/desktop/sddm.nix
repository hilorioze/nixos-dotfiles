{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  imports = [../../../common/features/desktop/login/sddm.nix];

  services.displayManager.sddm.settings.General.GreeterEnvironment = lib.mkForce (lib.concatStringsSep "," [
    # keep-sorted start
    "QML2_IMPORT_PATH=${config.programs.silentSDDM.package'}/share/sddm/themes/silent/components/"
    "QT_IM_MODULE=qtvirtualkeyboard"
    "__EGL_VENDOR_LIBRARY_FILENAMES=${pkgs.mesa}/share/glvnd/egl_vendor.d/50_mesa.json" # all monitors are on the amd card; with the `nvidia` library the login screen waits until that card is initialized
    # keep-sorted end
  ]);

  system.activationScripts.installSddmKwinOutputConfig = let
    sddmHome = config.users.users.sddm.home;

    kwinoutputConfig = pkgs.writeText "sddm-kwinoutputconfig.json" (builtins.toJSON [
      {
        name = "outputs";

        # edidIdentifier: python3 -c "import glob,struct;[print(f[16:-5].split('-',1)[1]+':',''.join(chr(((d[8]<<8|d[9])>>i&31)+64)for i in(10,5,0)),*struct.unpack('<HI',d[10:16]),d[16],d[17]+1990,0)for f in glob.glob('/sys/class/drm/card*-*/edid')if(d:=open(f,'rb').read())[16:]]"
        data = [
          {
            edidIdentifier = "AOC 12802 1502 50 2023 0";

            mode = {
              width = 2560;
              height = 1440;

              refreshRate = 143912; # the highest one over hdmi
            };
          }

          {
            edidIdentifier = "BNQ 32639 0 38 2020 0";

            mode = {
              width = 1920;
              height = 1080;

              refreshRate = 120000; # at 144 hz the screen stays black through the current MST hub
            };
          }

          {
            edidIdentifier = "MSI 40130 0 5 2024 0";

            mode = {
              width = 2560;
              height = 1440;

              refreshRate = 180000;
            };
          }
        ];
      }

      {
        name = "setups";

        data = [
          {
            outputs = [
              {
                enabled = true;

                outputIndex = 1;

                priority = 2;

                position = {
                  x = 0;
                  y = 360;
                };
              }

              {
                enabled = true;

                outputIndex = 0;

                priority = 1;

                position = {
                  x = 1920;
                  y = 0;
                };
              }

              {
                enabled = true;

                outputIndex = 2;

                priority = 3;

                position = {
                  x = 4480;
                  y = 0;
                };
              }
            ];
          }
        ];
      }
    ]);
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
        ${kwinoutputConfig} \
        ${sddmHome}/.config/kwinoutputconfig.json
    '';
  };
}
