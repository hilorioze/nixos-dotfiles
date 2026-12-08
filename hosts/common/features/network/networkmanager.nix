{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  sops = {
    secrets = {
      # keep-sorted start
      "credentials/wifi/Redmi/psk" = {};
      "credentials/wireguard/interfaces/warp/private-key" = {};
      # keep-sorted end
    };

    templates."services/networkmanager.env" = {
      content = ''
        # keep-sorted start
        REDMI_PSK=${config.sops.placeholder."credentials/wifi/Redmi/psk"}
        WARP_WG_PRIVATE_KEY=${config.sops.placeholder."credentials/wireguard/interfaces/warp/private-key"}
        # keep-sorted end
      '';

      restartUnits = ["NetworkManager-ensure-profiles.service"];
    };
  };

  boot.extraModprobeConfig = ''
    options cfg80211 ieee80211_regdom=IE
  '';

  networking.networkmanager = {
    enable = true;

    plugins = [pkgs.networkmanager-openvpn];

    wifi.powersave = false; # prevent latency spikes

    dispatcherScripts = [
      # keep wifi only as a fallback for wired links (cable, usb tethering): with two addresses on one lan, each answering mdns with a cache flush, resolved on the other lan hosts loops on conflict queries ~10 times a second
      {
        source = let
          nmcli = lib.getExe' config.networking.networkmanager.package "nmcli";
        in
          pkgs.writeShellScript "nm-wifi-fallback.sh" ''
            type=$(${nmcli} --get-values GENERAL.TYPE device show $DEVICE_IFACE 2>/dev/null) # empty for a usb tethering link, gone by the time it goes down

            # react only to wired links, so wifi turned back on by hand stays alongside the cable
            case $NM_DISPATCHER_ACTION:$type in
              up:ethernet)
                ${nmcli} radio wifi off
                ;;
              down:ethernet | down:)
                # another wired link may stay up when one goes down
                if ! ${nmcli} --terse --fields TYPE,STATE device | ${lib.getExe pkgs.gnugrep} --quiet --line-regexp ethernet:connected; then
                  ${nmcli} radio wifi on
                fi
                ;;
            esac
          '';
      }
    ];

    ensureProfiles = {
      environmentFiles = [config.sops.templates."services/networkmanager.env".path];

      profiles = {
        # keep-sorted start block=yes newline_separated=yes
        Redmi = {
          connection = {
            type = "wifi";

            id = "Redmi";
          };

          wifi.ssid = "Redmi";

          wifi-security = {
            key-mgmt = "wpa-psk";

            psk = "$REDMI_PSK";
          };
        };

        philone = {
          connection = {
            type = "wifi";

            id = "philone";
          };

          wifi.ssid = "philone";
        };

        warp = {
          connection = {
            type = "wireguard";

            id = "warp";

            interface-name = "warp";

            autoconnect = false;
          };

          ipv4 = {
            method = "manual";

            address1 = "172.16.0.2/32";

            dns = "1.1.1.1;1.0.0.1;";
          };

          ipv6 = {
            method = "manual";

            address1 = "2606:4700:110:804e:1920:9926:d762:ad8a/128";

            dns = "2606:4700:4700::1111;2606:4700:4700::1001;";
          };

          wireguard.private-key = "$WARP_WG_PRIVATE_KEY";

          "wireguard-peer.bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=" = {
            endpoint = "162.159.192.1:2408"; # `engage.cloudflareclient.com` also resolves to an ipv6 endpoint, unreachable without global ipv6

            allowed-ips = "0.0.0.0/0;::/0;";

            persistent-keepalive = 25; # keep nat entries alive during inactivity
          };
        };
        # keep-sorted end
      };
    };
  };

  # no cellular modem; only grabs usb serial ports (phone edl, etc.)
  systemd.services.ModemManager.enable = false;
}
