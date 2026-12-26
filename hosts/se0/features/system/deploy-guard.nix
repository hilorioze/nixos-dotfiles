{
  # keep-sorted start
  config,
  pkgs,
  # keep-sorted end
  ...
}: {
  system.deployGuard = let
    guests = pkgs.lib.escapeShellArgs (builtins.attrNames config.virtualisation.agentbox.machines);
  in {
    checkHealth = pkgs.writeShellScript "check-se0" ''
      set -uo pipefail
      export PATH=${pkgs.lib.makeBinPath (with pkgs; [
        # keep-sorted start
        coreutils
        curl
        jq
        systemd
        tailscale
        # keep-sorted end
      ])}

      result=0

      # traefik only accepts gateway requests from the tailnet; connect to this host without a dns lookup
      address=$(timeout 3 tailscale ip -4) || result=1

      probe() {
        [[ -n $address ]] || return 1

        curl --cacert ${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt --noproxy '*' --silent --show-error --fail --max-time 4 --resolve "$1:443:$address" "https://$1$2" "''${@:3}"
      }

      for service in claude-code-gateway cliproxyapi; do
        probe "$service.${config.networking.domain}" /healthz | jq --exit-status '.status == "ok"' >/dev/null || {
          echo "$service unavailable" >&2
          result=1
        }
      done

      [[ $(probe idm.${config.networking.domain} /-/health/ready/ --output /dev/null --write-out '%{http_code}') == 200 ]] || result=1

      for name in ${guests}; do
        machine=agentbox-$name

        guest=/nix/var/nix/profiles/per-container/$machine/system
        [[ -L $guest ]] || continue # its bootstrap is still installing it, which takes longer than the rollout waits

        unit=systemd-nspawn@$machine.service
        systemctl is-active --quiet "$unit" || result=1
        systemctl is-active --quiet "hermes-$name.service" || result=1

        # a reload can leave the old gateway draining while systemd already reports the service as active
        pid=$(systemctl show "hermes-$name.service" --property=MainPID --value)
        if [[ $pid =~ ^[1-9][0-9]*$ ]] && read -r -a process <"/proc/$pid/stat" &&
          jq --exit-status --argjson pid "$pid" --argjson started "''${process[21]}" '
            .pid == $pid and .start_time == $started and .gateway_state == "running" and .restart_requested == false and
            (.platforms.telegram | .writer_pid == $pid and .writer_start_time == $started and .state == "connected" and .needs_attention == false)
          ' "/var/lib/hermes/$name/gateway_state.json" >/dev/null; then
          :
        else
          echo "hermes-$name not connected to telegram" >&2
          result=1
        fi

        [[ -x $guest/init && -s $guest/etc/os-release ]] || result=1

        # older nspawn units resolve both absolute links before the store is mounted
        if [[ $(systemctl show "$unit" --property=Environment --value) != *SYSTEMD_NSPAWN_CHECK_OS_RELEASE=0* ]]; then
          root=/var/lib/machines/$machine
          static=$(readlink "$root/etc/static")
          release=$(readlink "$root$static/os-release")
          [[ $(readlink "$root/etc/os-release") == /etc/static/os-release && $release == /nix/store/* && -s $root$release ]] || result=1
        fi
      done

      exit $result
    '';

    recoverServices = pkgs.writeShellScript "recover-se0" ''
      set -u
      for name in ${guests}; do
        systemctl start --no-block "systemd-nspawn@agentbox-$name.service" "hermes-$name.service"
      done

      systemctl start --no-block cliproxyapi.service claude-code-gateway.service

      # a busy traefik can stop serving tls while its unit stays active
      if ! ${pkgs.curl}/bin/curl --cacert ${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt --noproxy '*' --silent --fail --max-time 4 --resolve cliproxyapi.${config.networking.domain}:443:127.0.0.1 https://cliproxyapi.${config.networking.domain}/healthz >/dev/null; then
        systemctl restart --no-block traefik.service
      fi
    '';
  };
}
