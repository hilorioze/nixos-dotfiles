{
  # keep-sorted start
  lib',
  lib,
  pkgs,
  # keep-sorted end
  ...
}: let
  port = 4000;
in {
  networking.firewall.allowedTCPPorts = [port];

  systemd.services.mud = lib.mkMerge [
    lib'.systemd.hardening

    {
      description = "Gull Rock MUD server";

      wantedBy = ["multi-user.target"];

      serviceConfig = {
        DynamicUser = true;

        ExecStart = "${lib.getExe pkgs.mud} --host 0.0.0.0 --port ${toString port}";

        Restart = "always";
        RestartSec = 2;
      };
    }
  ];
}
