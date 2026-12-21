{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  # publish ports on the home router through upnp; put the mappings back when the router drops them
  systemd = {
    timers.upnp-port-mappings = {
      wantedBy = ["timers.target"];

      timerConfig.OnCalendar = "*:0/15";
    };

    services.upnp-port-mappings = {
      wantedBy = ["multi-user.target"];

      after = ["network-online.target"];
      wants = ["network-online.target"];

      serviceConfig = {
        Type = "oneshot";

        ExecStart = lib.escapeShellArgs ([
            (pkgs.writers.writePython3 "upnp-port-mappings" {
              libraries = [pkgs.python3Packages.miniupnpc];

              doCheck = false; # treefmt lints the script with ruff
            } (builtins.readFile ./port-mappings.py))
          ]
          ++ config.networking.upnp.portMappings);
      };
    };
  };
}
