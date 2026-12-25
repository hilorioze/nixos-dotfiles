{
  # keep-sorted start
  config,
  lib',
  lib,
  outputs,
  pkgs,
  # keep-sorted end
  ...
}: let
  nflogGroup = 10;

  # let the sleep proxies take the tailnet node, wherever the host sleeps
  announceSleep = let
    proxies = lib.filterAttrs (_: host: host.config.networking.sleepProxy.priority != null) outputs.nixosConfigurations;
  in
    pkgs.writeShellScript "announce-sleep" ''
      # only the proxies read the tailnet state, through the tailnet or not; armored, since shell variables hold no nul bytes
      declare -A announcements
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: host: "announcements[${host.config.networking.hostName}]=$(${lib.getExe pkgs.age} --armor --recipient '${builtins.readFile ../../../../${name}/ssh_host_ed25519_key.pub}' </var/lib/tailscale/tailscaled.state)") proxies)}

      # an offline proxy holds up only its own announcement
      for proxy in ''${!announcements[@]}; do
        ${lib.getExe pkgs.socat} -u - TCP:$(${lib.getExe config.services.tailscale.package} ip --4 $proxy):${toString config.networking.wakeOnDemand.sleepAnnouncementPort},connect-timeout=2 <<<''${announcements[$proxy]} &
      done
      wait
    '';
in {
  networking = {
    # connections that wake the destination up and keep it awake
    wakeOnDemand.triggers = [
      "tcp dport { ${lib.concatMapStringsSep ", " toString config.services.openssh.ports} }"

      # keep-sorted start numeric=yes
      "icmp type echo-request"
      "icmpv6 type echo-request"
      "tcp dport 9757" # wivrn
      "tcp dport 27036" # steam remote play
      "tcp dport 27037" # steam remote play
      # keep-sorted end
    ];

    nftables.tables.wake-on-demand = {
      family = "inet";

      content = ''
        chain input {
          type filter hook input priority filter; policy accept;

          iifname "lo" accept

          ${lib.concatMapStringsSep "\n" (trigger: "${trigger} limit rate 1/second log group ${toString nflogGroup}") config.networking.wakeOnDemand.triggers}
        }
      '';
    };
  };

  # a hook of `systemd-sleep` runs right before the kernel suspends, so tailscaled has no time to publish endpoints without the lan addresses; peers pick wake relays by those endpoints
  environment.etc."systemd/system-sleep/sleep-proxy".source = pkgs.writeShellScript "sleep-proxy" ''
    case $1 in
      pre)
        ${announceSleep}

        # drop the lan ipv4 addresses, so a nic's arp offload stops answering for them and a sleep proxy takes them over; networkmanager brings them back after resume
        for interface in $(${lib.getExe' pkgs.iproute2 "ip"} --json --details link show | ${lib.getExe pkgs.jq} --raw-output '.[] | select(.parentbus) | .ifname'); do
          ${lib.getExe' pkgs.iproute2 "ip"} --family inet address flush dev $interface scope global
        done
        ;;
      post)
        # wait for the connection that woke the host from the start; a wait from before the sleep would run out right away
        ${lib.getExe' config.systemd.package "systemctl"} restart --no-block stay-awake-on-demand.service

        # take the tailnet node back from a sleep proxy: the new disco key makes the peers drop its endpoints
        ${lib.getExe config.services.tailscale.package} debug rotate-disco-key
        ;;
    esac
  '';

  services.openssh.settings.ClientAliveInterval = 60; # keep packets coming from the client of an idle session

  # systemd keeps `user.slice` frozen until the system is fully awake, and sshd accepts connections earlier
  security.pam.services.sshd.rules.session.wait-for-thaw = {
    order = config.security.pam.services.sshd.rules.session.systemd.order - 10; # `pam_systemd` fails to create a session in the frozen `user.slice`

    control = "optional";

    modulePath = "${config.security.pam.package}/lib/security/pam_exec.so";

    args = let
      waitForThaw = pkgs.writeShellScript "wait-for-thaw" ''
        for _ in {1..100}; do
          [[ $(${lib.getExe' config.systemd.package "systemctl"} show --property=FreezerState --value user.slice) == running ]] && break

          ${lib.getExe' pkgs.coreutils "sleep"} 0.1
        done
      '';
    in [
      "type=open_session"
      "${waitForThaw}"
    ];
  };

  systemd.services = {
    # a sleep proxy holds the tailnet node of a host that is off too
    announce-shutdown = lib.mkMerge [
      lib'.systemd.hardening

      {
        wantedBy = ["multi-user.target"];

        # it stops before tailscaled and the network
        after = [
          # keep-sorted start
          "network-online.target"
          "tailscaled.service"
          # keep-sorted end
        ];
        wants = ["network-online.target"];

        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;

          ExecStop = pkgs.writeShellScript "announce-shutdown" ''
            # a switch stops the unit too
            if [[ $(${lib.getExe' config.systemd.package "systemctl"} is-system-running) == stopping ]]; then
              ${announceSleep}
            fi
          '';
        };
      }
    ];

    stay-awake-on-demand = lib.mkMerge [
      lib'.systemd.hardening

      {
        wantedBy = ["multi-user.target"];

        restartIfChanged = false; # stopping it drops its `sleep` lock, and a laptop with its lid closed suspends in the middle of the switch

        path = with pkgs; [
          # keep-sorted start
          jq
          tcpdump
          # keep-sorted end
        ];

        script = ''
          wait_for_silence='while read -r -t 90 _; do :; done' # longer than the pauses between the packets of an idle ssh session

          # the start counts as a trigger: the host wakes or boots for a connection still on its way, and the network takes seconds to come back, while powerdevil suspends a laptop with its lid closed right after the resume
          { echo; tcpdump --interface=nflog:${toString nflogGroup} --immediate-mode -l -n; } | while read -r _; do
            until systemd-inhibit --what=sleep:handle-lid-switch --who=wake-on-demand --why="Accessed over the network" ${pkgs.runtimeShell} -c "$wait_for_silence"; do # `handle-lid-switch`: logind ignores `sleep` locks when the lid closes on the login screen
              sleep 1 # logind refuses `sleep` locks until it finishes waking the system up
            done

            # logind and powerdevil act on the lid closing, not on it being closed, so a lid closed under the lock would keep the laptop awake until the idle timeout
            if [ "$(busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager LidClosed)" = "b true" ] && [ "$(busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager Docked)" = "b false" ] && ! busctl --json=short call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager ListInhibitors | jq --exit-status '.data[0][] | select(.[3] == "block" and (.[0] | split(":") | index("sleep")))' >/dev/null; then # other locks, such as a wivrn session, keep it awake
              systemctl suspend --check-inhibitors=no # `--check-inhibitors=yes` also refuses while another user is logged in
            fi
          done
        '';

        serviceConfig = {
          CapabilityBoundingSet = ["CAP_NET_ADMIN"]; # `tcpdump` reads the triggers from nflog
          RestrictAddressFamilies = [
            # keep-sorted start
            "AF_INET"
            "AF_INET6"
            "AF_NETLINK"
            "AF_UNIX"
            # keep-sorted end
          ];

          Restart = "always";
          RestartSec = 5;
        };
      }
    ];
  };
}
