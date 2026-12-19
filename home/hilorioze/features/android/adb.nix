{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  sops.secrets."apps/adb/private-key".path = "${config.home.homeDirectory}/.android/adbkey";

  systemd.user = {
    # start one adb server for every client on first use; a client otherwise forks its own with its terminal's environment
    sockets.adb = {
      Install.WantedBy = ["sockets.target"];

      Socket.ListenStream = "127.0.0.1:5037";
    };

    services =
      {
        adb = {
          # the server loads `adbkey` only at start and stays keyless if sops-nix hasn't written it yet
          Unit = {
            After = ["sops-nix.service"];
            Wants = ["sops-nix.service"];
          };

          Service = {
            Environment = "ADB_TCP_KEEPALIVE_INTERVAL=0"; # let connected devices sleep; units don't get the session variables

            ExecStart = "${lib.getExe' pkgs.android-tools "adb"} -L acceptfd:3 server nodaemon"; # `acceptfd:3` is the socket systemd passes
          };
        };
      }
      # keep these devices connected over the tailnet, home and away
      // lib.genAttrs (map (device: "adb-connect@${device}") [
        # keep-sorted start
        "philone"
        "puest"
        "rhilone"
        "tab8"
        # keep-sorted end
      ]) (_: {
        Install.WantedBy = ["default.target"];

        Unit = {
          After = ["adb.socket"];
          Requires = ["adb.socket"];
        };

        Service = {
          ExecStart = "${lib.getExe (pkgs.writeShellApplication {
            name = "adb-connect";

            runtimeInputs = [pkgs.android-tools];

            text = ''
              device=$1

              delay=10

              while true; do
                case $(adb connect "$device") in
                  "connected to "* | "already connected to "*)
                    delay=10

                    # waits inside the adb server without any traffic; returns once adb gives up reconnecting after a drop
                    adb -s "$device:5555" wait-for-disconnect
                    ;;
                  *)
                    delay=$((delay * 2 > 300 ? 300 : delay * 2)) # retry an unreachable device less and less often, up to every 5min
                    ;;
                esac

                sleep $delay
              done
            '';
          })} %i";

          # `wait-for-disconnect` fails when the adb server stops
          Restart = "always";
          RestartSec = 10;
        };
      });
  };
}
