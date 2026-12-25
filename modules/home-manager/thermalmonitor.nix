{
  # keep-sorted start
  lib',
  lib,
  # keep-sorted end
  ...
}: {
  options.programs.thermalmonitor.settings = lib.mkOption {
    type = with lib.types;
      submodule {
        options = {
          appearance = lib.mkOption {
            type = submodule {
              options = {
                chartAutomaticScale = lib'.options.nullable bool;
                chartFromY = lib'.options.nullable int;
                chartToY = lib'.options.nullable int;
                enableDangerColor = lib'.options.nullable bool;
                fontScale = lib'.options.nullable number;
                meltdownThreshold = lib'.options.nullable int;
                showStats = lib'.options.nullable bool;
                showUnit = lib'.options.nullable bool;
                swapLabels = lib'.options.nullable bool;
                warningThreshold = lib'.options.nullable int;
              };
            };

            default = {};
          };

          behavior = lib.mkOption {
            type = submodule {
              options = {
                scrollApplet = lib'.options.nullable bool;
                scrollAppletOpensPopup = lib'.options.nullable bool;
                scrollPopup = lib'.options.nullable bool;
                scrollWraparound = lib'.options.nullable bool;
                statsHistory = lib'.options.nullable int;
                temperatureUnit = lib'.options.nullable (enum [
                  # keep-sorted start
                  "celsius"
                  "fahrenheit"
                  # keep-sorted end
                ]);
                updateInterval = lib'.options.nullable number;
              };
            };

            default = {};
          };

          general = lib.mkOption {
            type = submodule {
              options.sensors =
                (lib'.options.nullable (listOf (submodule {
                  options = {
                    name = lib.mkOption {
                      type = str;
                    };

                    sensorId = lib.mkOption {
                      type = str;
                    };
                  };
                })))
                // {
                  apply = sensors:
                    if sensors == null
                    then null
                    else builtins.toJSON sensors;
                };
            };

            default = {};
          };

          state = lib.mkOption {
            type = submodule {
              options.pinned = lib'.options.nullable bool;
            };

            default = {};
          };
        };
      };

    default = {};

    # the names the applet itself gives the groups
    apply = settings:
      lib'.attrsets.pruneAttrs {
        Appearance = settings.appearance;
        Behavior = settings.behavior;
        General = settings.general;
        State = settings.state;
      };
  };
}
