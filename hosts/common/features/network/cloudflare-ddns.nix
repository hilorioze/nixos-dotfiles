{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  sops = {
    secrets."credentials/cloudflare/zones/hilorioze.com/api-token" = {};

    templates."services/cloudflare-ddns.env" = {
      content = ''
        CLOUDFLARE_API_TOKEN=${config.sops.placeholder."credentials/cloudflare/zones/hilorioze.com/api-token"}
      '';

      owner = config.services.cloudflare-ddns.user;

      restartUnits = ["cloudflare-ddns.service"];
    };
  };

  services.cloudflare-ddns = {
    enable = true;

    credentialsFile = config.sops.templates."services/cloudflare-ddns.env".path;

    domains = [config.networking.fqdn];

    provider = {
      ipv4 = "local";
      ipv6 = "none";
    };

    updateCron = "@once"; # whatever holds the host's address starts it again on every change
  };

  # each host runs only one of these, so only its hook fires
  networking = let
    startUpdate = "${lib.getExe' config.systemd.package "systemctl"} start --no-block cloudflare-ddns.service"; # not `restart`: the stop cuts off a running update, which then exits with a failure, as the one `network-online.target` starts while the connection comes up at boot
  in {
    networkmanager.dispatcherScripts = [
      {
        source = pkgs.writeShellScript "nm-cloudflare-ddns.sh" ''
          case $NM_DISPATCHER_ACTION in
            up|dhcp4-change)
              ${startUpdate}
              ;;
          esac
        '';
      }
    ];

    dhcpcd = {
      wait = "ipv4"; # hold `network-online.target` until the ipv4 lease, the address the first update reads; by default a router advertisement alone reaches it

      runHook = ''
        if [ -n "$new_ip_address" ] && [ "$new_ip_address" != "$old_ip_address" ]; then
          ${startUpdate}
        fi
      '';
    };
  };

  # dhcpcd runs its hooks as its own unprivileged user, named so by the nixpkgs module
  security.polkit = {
    enable = true;

    extraConfig = ''
      polkit.addRule(function (action, subject) {
        if (action.id == "org.freedesktop.systemd1.manage-units" && action.lookup("unit") == "cloudflare-ddns.service" && action.lookup("verb") == "start" && subject.user == "dhcpcd") {
          return polkit.Result.YES;
        }
      });
    '';
  };

  systemd.services.cloudflare-ddns = {
    wantedBy = lib.mkIf config.networking.networkmanager.enable (lib.mkForce []); # leave the start to the hook above, which runs at boot too; `multi-user.target` also starts it on every switch, and one that restarts `wpa_supplicant` fails on it while wifi is down

    after = ["nss-lookup.target"];

    startLimitIntervalSec = 0; # the hooks above start it for every interface that comes up, all within a second when networkmanager itself restarts; don't fail on systemd's start limit

    serviceConfig.RestrictAddressFamilies = ["AF_UNIX"]; # reach nsncd while tailscale's dns in `/etc/resolv.conf` is still starting
  };
}
