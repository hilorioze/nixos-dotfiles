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
  claimInterface = "sleep-proxy";

  # the triggers of the hosts with wake-on-demand, whose nodes stay with a proxy while they sleep
  sleepers = lib.filterAttrs (_: triggers: triggers != []) (lib.mapAttrs (_: host: host.config.networking.wakeOnDemand.triggers) outputs.nixosConfigurations);

  substitutes = lib.attrNames sleepers;
in {
  boot.kernel.sysctl."net.ipv4.conf.all.forwarding" = lib.mkIf config.networking.sleepProxy.lan true; # the kernel passes the packets to the claimed addresses on to the claim interface only when forwarding

  networking = {
    # the substitutes reach the tailnet through the host
    nat = {
      enable = true;

      internalInterfaces = ["ve-*"];
    };

    firewall.allowedUDPPorts = lib.mkIf config.networking.sleepProxy.lan [5353]; # mdns

    nftables.tables.sleep-proxy = lib.mkIf config.networking.sleepProxy.lan {
      family = "inet";

      content = ''
        chain forward {
          type filter hook forward priority filter; policy accept;

          oifname "${claimInterface}" jump wake
        }

        chain output {
          type filter hook output priority filter; policy accept;

          oifname "${claimInterface}" jump wake
        }

        # `sleep-proxy` reads the packets that reach the claim interface and wakes their destinations
        chain wake {
          ${lib.concatMapStringsSep "\n" (trigger: "${trigger} ct state new accept") (lib.unique (lib.concatLists (lib.attrValues sleepers)))}

          drop
        }
      '';
    };
  };

  # a tailnet node with the sleeping host's keys, which takes its connections while it sleeps and wakes it on the triggers
  containers = lib.listToAttrs (lib.imap0 (index: sleeper: let
      nflogGroup = 11;
    in
      lib.nameValuePair sleeper {
        ephemeral = true; # the host's decrypted keys stay off the disk

        privateNetwork = true;
        hostAddress = "10.234.${toString index}.1";
        localAddress = "10.234.${toString index}.${toString (config.networking.sleepProxy.priority + 2)}"; # the proxies tell their substitutes apart by it

        enableTun = true;

        bindMounts."/run/sleep-proxy" = {};

        config = {
          nixpkgs.pkgs = pkgs; # the host's packages with its overlays; evaluating nixpkgs again costs time too

          networking = {
            hostName = sleeper;

            useHostResolvConf = false; # the host's resolver listens on its own loopback

            firewall.enable = false; # the input chain drops everything from the tailnet, and only the host reaches the rest

            nftables = {
              enable = true;

              tables.substitute = {
                family = "inet";

                content = ''
                  chain input {
                    type filter hook input priority filter; policy accept;

                    iifname "tailscale0" ct state established,related accept # the answers to the substitute's own requests, such as the wake requests to the peers

                    # a connection without a reply stays new, so each of its packets repeats the magic packet
                    ${lib.concatMapStringsSep "\n" (trigger: "iifname \"tailscale0\" ${trigger} ct state new log group ${toString nflogGroup}") sleepers.${sleeper}}

                    # the peers wait for the host itself; an answer or a reset would end their connections
                    iifname "tailscale0" drop
                  }
                '';
              };
            };
          };

          services = {
            resolved.enable = true; # with no servers configured it asks its fallback ones

            tailscale = {
              enable = true;

              disableTaildrop = true; # files sent to the sleeping host would end up in the container
            };
          };

          systemd.services = {
            tailscaled = {
              environment.TS_DEBUG_MTU = config.systemd.services.tailscaled.environment.TS_DEBUG_MTU; # its packets take the host's path

              # `sleep-proxy` saves the host's keys and identity right before starting the substitute
              preStart = ''
                install --mode=600 /run/sleep-proxy/${sleeper}.state /var/lib/tailscale/tailscaled.state
              '';

              serviceConfig.EnvironmentFile = "/run/sleep-proxy/${sleeper}.env"; # `sleep-proxy` publishes the host's wake macs through it
            };

            wake = lib.mkMerge [
              lib'.systemd.hardening

              {
                wantedBy = ["multi-user.target"];

                path = [
                  # keep-sorted start
                  config.services.tailscale.package
                  pkgs.tcpdump
                  # keep-sorted end
                ];

                serviceConfig = {
                  CapabilityBoundingSet = [
                    # keep-sorted start
                    "CAP_DAC_READ_SEARCH" # the node files belong to `sleep-proxy`'s dynamic user on the host
                    "CAP_NET_ADMIN" # `tcpdump` reads the packets to the host from nflog
                    # keep-sorted end
                  ];
                  RestrictAddressFamilies = [
                    # keep-sorted start
                    "AF_INET"
                    "AF_INET6"
                    "AF_NETLINK"
                    "AF_UNIX"
                    # keep-sorted end
                  ];

                  ExecStart = let
                    substituteWake = pkgs.writers.writePython3 "substitute-wake" {
                      libraries = [pkgs.tailnet-wake];

                      doCheck = false; # treefmt already lints the script with ruff
                    } (builtins.readFile ./substitute-wake.py);
                  in "${substituteWake} --nflog-group ${toString nflogGroup} --node /run/sleep-proxy/${sleeper}.json --neighbours /run/sleep-proxy/${sleeper}.neighbours.json"; # `sleep-proxy` saves them right before starting the substitute

                  Restart = "always";
                  RestartSec = 5;
                };
              }
            ];
          };

          system.stateVersion = config.system.stateVersion;
        };
      })
    substitutes);

  # `sleep-proxy` starts a substitute when its host goes to sleep and stops it when the host is back
  security.polkit.extraConfig = ''
    polkit.addRule(function (action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" && subject.user == "sleep-proxy" && ${builtins.toJSON (map (sleeper: "container@${sleeper}.service") substitutes)}.indexOf(action.lookup("unit")) >= 0) {
        return polkit.Result.YES;
      }
    });
  '';

  systemd.services.sleep-proxy = lib.mkMerge [
    lib'.systemd.hardening

    {
      wantedBy = ["multi-user.target"];

      stopIfChanged = false; # restart it in place; by default a switch stops it, and the stop empties the runtime folder under the running substitutes

      after = ["tailscale-online.target"]; # `tailscaled` answers `status` before it has a tailnet address for `whois`
      wants = ["tailscale-online.target"];

      path = [
        # keep-sorted start
        config.services.tailscale.package
        config.systemd.package
        pkgs.age
        pkgs.iproute2
        # keep-sorted end
      ];

      serviceConfig = lib.mkMerge [
        {
          DynamicUser = true;

          # `ip` and zeroconf read the interfaces over netlink
          RestrictAddressFamilies = [
            # keep-sorted start
            "AF_INET"
            "AF_INET6"
            "AF_NETLINK"
            "AF_UNIX"
            # keep-sorted end
          ];

          LoadCredential = "ssh-host-key:${config.sops.secrets."services/openssh/host-keys/ed25519".path}"; # the tailnet states are encrypted for it

          UMask = "0077"; # the hosts' tailnet states

          RuntimeDirectory = "sleep-proxy";
          RuntimeDirectoryPreserve = "restart"; # the running substitutes have it mounted

          # the tailnet states of the hosts, and what a proxy in the lan learns of them
          StateDirectory = "sleep-proxy";

          ExecStart = let
            sleepProxy = pkgs.writers.writePython3 "sleep-proxy" {
              libraries = [
                # keep-sorted start
                pkgs.atomic-file
                pkgs.python3Packages.zeroconf
                pkgs.tailnet-wake
                # keep-sorted end
              ];

              doCheck = false; # treefmt already lints the script with ruff
            } (builtins.readFile ./sleep-proxy.py);
          in
            lib.concatStringsSep " " ([
                "${sleepProxy}"
                "--sleep-announcement-port ${toString config.networking.wakeOnDemand.sleepAnnouncementPort}"
                "--priority ${toString config.networking.sleepProxy.priority}"
                "--substitute-network 10.234.0.0/16" # the substitutes' own addresses, which they publish to the tailnet as endpoints
              ]
              ++ lib.optional config.networking.sleepProxy.lan "--claim-interface ${claimInterface}"
              ++ map (sleeper: "--substitute ${sleeper}=${config.containers.${sleeper}.localAddress}") substitutes
              ++ lib.mapAttrsToList (_: host: "--proxy ${host.config.networking.hostName}") (lib.filterAttrs (_: host: host.config.networking.sleepProxy.priority != null && host.config.networking.hostName != config.networking.hostName) outputs.nixosConfigurations));

          Restart = "always";
          RestartSec = 5;
        }

        (lib.mkIf config.networking.sleepProxy.lan (let
          # claim addresses, answer arp for them and read the packets to them
          capabilities = [
            # keep-sorted start
            "CAP_NET_ADMIN"
            "CAP_NET_RAW"
            # keep-sorted end
          ];
        in {
          AmbientCapabilities = capabilities;
          CapabilityBoundingSet = capabilities;

          RestrictAddressFamilies = ["AF_PACKET"]; # arp and the packets to the claimed addresses

          # the claims are routes through a dummy interface, which go away with it
          ExecStartPre = [
            "${lib.getExe' pkgs.iproute2 "ip"} link add ${claimInterface} type dummy"
            "${lib.getExe' pkgs.iproute2 "ip"} link set ${claimInterface} up"
          ];
          ExecStopPost = "${lib.getExe' pkgs.iproute2 "ip"} link delete ${claimInterface}";
        }))
      ];
    }
  ];
}
