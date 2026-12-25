{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  sops = {
    secrets =
      {
        "services/agentbox/github/access-token" = {}; # `agentbox-bootstrap@nixos-dotfiles`, a fine-grained token that reads the contents of every agentbox repository
      }
      // lib.mapAttrs' (name: _machine:
        lib.nameValuePair "services/agentbox/machines/${name}/age-key" {
          restartUnits = ["systemd-nspawn@agentbox-${name}.service"];
        })
      config.virtualisation.agentbox.machines;

    templates."services/agentbox/nix.conf".content = "access-tokens = github.com=${config.sops.placeholder."services/agentbox/github/access-token"}";
  };

  services.resolved.enable = false; # networkd turns it on, yet the host keeps resolving through openresolv and tailscale

  networking = {
    nat = {
      enable = true;

      internalInterfaces = ["agentbox"];

      externalInterface = "enp0s6";
    };

    # keep agentboxes off the host's private networks, the tailnet, cloud metadata and each other; only the internet stays reachable
    # only drops: a drop is final for the packet, while an accept would end just this chain and leave the verdict to podman's and tailscale's own tables
    nftables.tables.agentbox = let
      privateIPv4Networks = "{ 10.0.0.0/8, 100.64.0.0/10, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16 }";
      privateIPv6Networks = "{ fc00::/7, fe80::/10 }";
    in {
      family = "inet";

      content = ''
        chain forward {
          type filter hook forward priority filter; policy accept;

          iifname "agentbox" ip daddr ${privateIPv4Networks} drop
          iifname "agentbox" ip6 daddr ${privateIPv6Networks} drop

          iifname "agentbox" oifname != "${config.networking.nat.externalInterface}" ct state != { established, related } drop
        }

        # fixed-output builds share se0's network, and agentboxes start them through se0's nix daemon; keep them off se0's own addresses and the private networks too, all but the tailnet's dns, which se0 resolves through
        chain output {
          type filter hook output priority filter; policy accept;

          meta skgid ${toString config.ids.gids.nixbld} ip daddr 100.100.100.100 th dport 53 accept
          meta skgid ${toString config.ids.gids.nixbld} ip6 daddr fd7a:115c:a1e0::53 th dport 53 accept

          meta skgid ${toString config.ids.gids.nixbld} fib daddr type local drop

          meta skgid ${toString config.ids.gids.nixbld} ip daddr ${privateIPv4Networks} drop
          meta skgid ${toString config.ids.gids.nixbld} ip6 daddr ${privateIPv6Networks} drop
        }
      '';
    };
  };

  virtualisation.agentbox = let
    subnet = "10.233.0";
  in {
    domain = "agentbox.${config.networking.domain}"; # every agentbox gets its own zone under it

    bridge = {
      address = "${subnet}.1";
      prefixLength = 24;
    };

    mcpProxy.port = 8080; # each agentbox's mcpproxy listens on its address here for the agent runner

    machines = let
      mkMachine = index: {
        # keep-sorted start
        name,
        preauthKeyPrefix,
        sshHostKey,
        # keep-sorted end
      }:
        lib.nameValuePair name {
          address = "${subnet}.${toString (index + 2)}"; # the bridge has the first one

          inherit preauthKeyPrefix sshHostKey;

          flake = "github:hilorioze/agentbox-${name}";
        };
    in
      # the position gives the address: new ones go last, and removing one shifts those after it
      lib.listToAttrs (lib.imap0 mkMachine [
        {
          name = "hilorioze";

          preauthKeyPrefix = "2xgElYczG_s3";

          sshHostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIETRRMTdO+dBh6RG00O60lVd/z36yBAbWB82ppxgyo6O";
        }

        {
          name = "alex";

          preauthKeyPrefix = "d-xw9h_sSiBz";

          sshHostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIuf9c4YZ3ymWuEyT3FLGi2x/s2D3pdwfGvxHvzxgvoR";
        }

        {
          name = "shared";

          preauthKeyPrefix = "L_m4KhXohfF3";

          sshHostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEw8SKk/R3BtflYV1p0iB4BtX5V0wg2BzbKv4TRHQpYl";
        }

        {
          name = "zikkk";

          preauthKeyPrefix = "wcS666VS4BCa";

          sshHostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAsCUk89FxVkMhz695oX5FgXwpQ92g9M6QahTanphJeS";
        }

        {
          name = "cat";

          preauthKeyPrefix = "gm_dPaWwm7mG";

          sshHostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIN4d28k/4wovDJzaYTBhUvHZOe9DtbxcGQVCuVOdcLTV";
        }
      ]);
  };

  # the substituters of the agentboxes' `nixConfig`, which se0's daemon refuses an untrusted user unless it trusts them itself
  nix.settings = {
    trusted-substituters = [
      # keep-sorted start
      "https://cache.thalheim.io?priority=42"
      "https://nix-community.cachix.org?priority=41"
      # keep-sorted end
    ];

    extra-trusted-public-keys = ["cache.thalheim.io-1:R7msbosLEZKrxk/lKxf9BTjOOH7Ax3H0Qj0/6wiHOgc="]; # nix-community's is se0's own
  };

  systemd = {
    # cap all agentboxes together: their memory hogs reclaim and get oom-killed inside the cap instead of swapping se0's own services out
    slices.machine-agentbox.sliceConfig = {
      MemoryMax = "10G";
      MemorySwapMax = "4G";
    };

    network = {
      enable = true;

      wait-online.enable = false; # networkd owns only the agentbox bridge, which never decides whether the host is online

      # leave the routing of sslh, tailscale and dhcpcd alone
      config.networkConfig = {
        ManageForeignRoutingPolicyRules = false;
        ManageForeignRoutes = false;
        ManageForeignNextHops = false;
      };

      netdevs."40-agentbox".netdevConfig = {
        Kind = "bridge";

        Name = "agentbox";
      };

      networks = {
        "40-agentbox" = {
          matchConfig.Name = "agentbox";

          address = ["${config.virtualisation.agentbox.bridge.address}/${toString config.virtualisation.agentbox.bridge.prefixLength}"];

          networkConfig.ConfigureWithoutCarrier = true; # keep the gateway address while no agentbox runs, so services on the host can bind to it

          linkConfig.RequiredForOnline = "no";
        };

        # the host side of every agentbox's veth
        "40-agentbox-ports" = {
          matchConfig.Name = "vb-*";

          networkConfig.Bridge = "agentbox"; # without it, networkd detaches the port nspawn enslaved

          bridgeConfig.Isolated = true; # agentboxes reach only the host, never each other

          linkConfig.RequiredForOnline = "no";
        };
      };
    };

    tmpfiles.settings.agentbox =
      lib.concatMapAttrs (name: _machine: {
        # keep-sorted start
        "/nix/var/nix/gcroots/agentbox/${name}".d = {};
        "/nix/var/nix/gcroots/per-container/agentbox-${name}".d = {};
        "/nix/var/nix/profiles/per-container/agentbox-${name}".d = {};
        # keep-sorted end
      })
      config.virtualisation.agentbox.machines;

    # rerun on every root nix adds or garbage collection drops
    paths.agentbox-gcroots = {
      wantedBy = ["paths.target"];

      pathConfig.PathChanged = "/nix/var/nix/gcroots/auto";
    };

    nspawn =
      lib.mapAttrs' (name: _machine:
        lib.nameValuePair "agentbox-${name}" {
          settings = {
            Exec = {
              Boot = true;

              PrivateUsers = "pick"; # map the agentbox's root to an unprivileged range of host ids
            };

            Files = {
              PrivateUsersOwnership = "auto";

              # every agentbox shares se0's store: reads it, and writes through se0's daemon as an untrusted user; nix picks the daemon on its own while it can't write the state
              BindReadOnly = map (path: "${path}:${path}:idmap") [
                # keep-sorted start
                "/nix/store"
                "/nix/var/nix"
                # keep-sorted end
              ];

              # its generations and roots, where se0's garbage collection finds them
              Bind = map (directory: "/nix/var/nix/${directory}/per-container/agentbox-${name}:/nix/var/nix/${directory}:idmap") [
                # keep-sorted start
                "gcroots"
                "profiles"
                # keep-sorted end
              ];
            };

            Network.Bridge = "agentbox";
          };
        })
      config.virtualisation.agentbox.machines;

    services =
      {
        agentbox-gcroots = {
          description = "Keep the indirect garbage collector roots of the agentboxes";

          path = [pkgs.findutils];

          serviceConfig.Type = "oneshot";

          unitConfig.StartLimitIntervalSec = 0; # a booting agentbox adds a burst of roots, each a trigger

          # nix records an indirect root, such as a `result` link or a profile in a home, by the path the agentbox sees, which se0's garbage collection resolves against its own root and then deletes as stale; keep each through the same path inside the agentbox's root
          script = ''
            for root in /nix/var/nix/gcroots/auto/*; do
              target=$(readlink $root)

              for name in ${toString (lib.attrNames config.virtualisation.agentbox.machines)}; do
                if [[ -L "/var/lib/machines/agentbox-$name$target" ]]; then
                  ln --symbolic --force --no-dereference "/var/lib/machines/agentbox-$name$target" /nix/var/nix/gcroots/agentbox/$name/''${root##*/}
                fi
              done
            done

            find /nix/var/nix/gcroots/agentbox -xtype l -delete # the roots the agentboxes removed
          '';
        };
      }
      // lib.mapAttrs' (name: machine:
        lib.nameValuePair "agentbox-${name}-bootstrap" {
          description = "Install the first system of the ${name} agentbox";

          wantedBy = ["machines.target"];

          after = ["network-online.target"];
          wants = ["network-online.target"];

          unitConfig.ConditionPathIsSymbolicLink = "!/nix/var/nix/profiles/per-container/agentbox-${name}/system"; # from then on the agentbox manages its own generations, which no host deploy or reboot replaces

          restartIfChanged = false; # a deploy during the install would start it over

          path = [
            # keep-sorted start
            config.nix.package
            pkgs.util-linux
            # keep-sorted end
          ];

          environment = {
            NIX_USER_CONF_FILES = "%d/nix.conf";

            HOME = "/tmp"; # nix caches the fetched source under `~`, which the private tmp throws away
          };

          serviceConfig = {
            Type = "exec"; # the activation waits for the start of every new unit, and an install outlasts deploy-rs' confirmation timeout

            PrivateTmp = true;

            StateDirectory = "machines/agentbox-${name}";

            LoadCredential = ["nix.conf:${config.sops.templates."services/agentbox/nix.conf".path}"];
          };

          script = ''
            # one install at a time: several at once exhaust se0's memory and cpu
            flock /run/lock/agentbox-bootstrap \
              nix build --no-link --profile /nix/var/nix/profiles/per-container/agentbox-${name}/system ${machine.flake}#nixosConfigurations.agentbox-${name}.config.system.build.toplevel

            # nspawn boots a root with an os release, a `/usr` and an init, and the first activation replaces the init with its own
            mkdir --parents $STATE_DIRECTORY/etc $STATE_DIRECTORY/sbin $STATE_DIRECTORY/usr
            touch $STATE_DIRECTORY/etc/os-release
            ln --symbolic --force /nix/var/nix/profiles/system/init $STATE_DIRECTORY/sbin/init

            systemctl start --no-block systemd-nspawn@agentbox-${name}.service
          '';
        })
      config.virtualisation.agentbox.machines
      // lib.mapAttrs' (name: _machine:
        lib.nameValuePair "systemd-nspawn@agentbox-${name}" {
          overrideStrategy = "asDropin";

          wantedBy = ["machines.target"];

          unitConfig = let
            systemProfile = "/nix/var/nix/profiles/per-container/agentbox-${name}/system";
          in {
            ConditionPathIsSymbolicLink = systemProfile; # until then its bootstrap installs the system and starts it
            AssertPathExists = "${systemProfile}/etc/os-release"; # check the installed generation in the shared store
          };

          environment.SYSTEMD_NSPAWN_CHECK_OS_RELEASE = "0"; # nspawn checks the guest's `/etc/os-release` before mounting the store its symlink points into

          serviceConfig = {
            Slice = "machine-agentbox.slice";

            LoadCredential = ["sops.age-key:${config.sops.secrets."services/agentbox/machines/${name}/age-key".path}"]; # `.nspawn` files can't pass credentials, and sops-nix's ramfs can't be idmapped for a bind mount

            ExecStart = [
              "" # replace the stock command, adding the credential
              "systemd-nspawn --quiet --keep-unit --boot --link-journal=try-guest --network-veth -U --settings=override --machine=%i --load-credential=sops.age-key:sops.age-key"
            ];
          };
        })
      config.virtualisation.agentbox.machines;
  };
}
