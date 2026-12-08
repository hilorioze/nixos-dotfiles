{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: let
  nflogGroups = {
    wake = 9;
    stayAwake = 10;
  };
in {
  networking.nftables.tables.wake-on-demand = {
    family = "inet";

    content = let
      # connections that wake the destination up and keep it awake
      triggers = [
        "tcp dport { ${lib.concatMapStringsSep ", " toString config.services.openssh.ports} }"

        # keep-sorted start numeric=yes
        "icmp type echo-request"
        "icmpv6 type echo-request"
        "tcp dport 9757" # wivrn
        "tcp dport 27036" # steam remote play
        "tcp dport 27037" # steam remote play
        # keep-sorted end
      ];

      mkTriggerRules = statements: lib.concatMapStringsSep "\n" (trigger: "${trigger} ${statements}") triggers;
    in ''
      chain output {
        type filter hook output priority filter; policy accept;

        oifname "lo" accept

        # a connection without a reply stays new, so each of its packets repeats the magic packet
        ${mkTriggerRules "ct state new log group ${toString nflogGroups.wake}"}
      }

      chain input {
        type filter hook input priority filter; policy accept;

        iifname "lo" accept

        ${mkTriggerRules "limit rate 1/second log group ${toString nflogGroups.stayAwake}"}
      }
    '';
  };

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
    wake-on-demand = {
      wantedBy = ["multi-user.target"];

      stopIfChanged = false; # restart it in place; by default a switch keeps it stopped to the end, and no peer wakes meanwhile

      path = [
        # keep-sorted start
        config.services.tailscale.package
        pkgs.tcpdump
        # keep-sorted end
      ];

      serviceConfig = {
        DynamicUser = true;

        # let `tcpdump` read the nflog group
        AmbientCapabilities = [
          # keep-sorted start
          "CAP_NET_ADMIN"
          "CAP_NET_RAW"
          # keep-sorted end
        ];

        ExecStart = let
          wakeOnDemand = pkgs.writers.writePython3 "wake-on-demand" {
            doCheck = false; # treefmt lints the script with ruff
          } (builtins.readFile ./wake-on-demand.py);
        in "${wakeOnDemand} --nflog-group ${toString nflogGroups.wake}";

        Restart = "always";
        RestartSec = 5;
      };
    };

    stay-awake-on-demand = {
      wantedBy = ["multi-user.target"];

      restartIfChanged = false; # stopping it drops its `sleep` lock, and a laptop with its lid closed suspends in the middle of the switch

      path = [
        # keep-sorted start
        pkgs.jq
        pkgs.tcpdump
        # keep-sorted end
      ];

      script = ''
        wait_for_silence='while read -r -t 90 _; do :; done' # longer than the pauses between the packets of an idle ssh session

        tcpdump --interface=nflog:${toString nflogGroups.stayAwake} --immediate-mode -l -n | while read -r _; do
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
        Restart = "always";
        RestartSec = 5;
      };
    };
  };
}
