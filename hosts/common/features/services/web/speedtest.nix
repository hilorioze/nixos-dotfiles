{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  imports = [../../network/avahi.nix];

  services = {
    avahi.settings.publish.disable-user-service-publishing = false; # for `avahi-publish`

    traefik.dynamicConfigOptions.http = {
      routers = {
        speedtest = {
          entryPoints = ["http"];
          rule = "Host(`speedtest.local`)";

          service = "speedtest";
        };

        speedtest-health = {
          entryPoints = ["https"];
          rule = "Host(`speedtest.${config.networking.fqdn}`) && Path(`/backend/empty`)"; # only the health check for the monitoring, the page stays lan only

          service = "speedtest";
        };
      };

      services.speedtest.loadBalancer.servers = [{url = "http://127.0.0.1:${toString config.services.librespeed.settings.listen_port}";}];
    };

    librespeed = {
      enable = true;

      downloadIPDB = false;

      settings = {
        bind_address = "127.0.0.1"; # only traefik reaches it; the firewall lets the whole tailnet in

        assets_path = ""; # the built-in page tests against whichever address it was opened by
      };
    };
  };

  systemd.services.speedtest-mdns = {
    wantedBy = ["multi-user.target"];

    after = ["avahi-daemon.service" "network-online.target"];
    requires = ["avahi-daemon.service"];
    wants = ["network-online.target"];

    script = ''
      address=$(${lib.getExe' pkgs.iproute2 "ip"} --json route get 1.1.1.1 | ${lib.getExe pkgs.jq} --raw-output '.[0].prefsrc') # the lan one

      exec ${lib.getExe' config.services.avahi.package "avahi-publish"} --address --no-reverse speedtest.local $address # the address already points back to the host's name
    '';

    serviceConfig = {
      DynamicUser = true;

      Restart = "always";
      RestartSec = 5;
    };
  };
}
