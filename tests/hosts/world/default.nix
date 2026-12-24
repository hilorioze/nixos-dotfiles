# the internet as the host vm sees it: one machine that leases it an address, routes it, takes every address and name, answers https with certificates of the test's authority and runs the services the host signs up with
{
  # keep-sorted start
  certificateAuthority,
  githubRepositories,
  kurigram,
  loginServer,
  nfsShares,
  tailnetKey,
  takenAddresses,
  telegramAuthKeys,
  # keep-sorted end
}: {
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  virtualisation.vlans = [1];

  networking = {
    firewall.enable = false;

    # the peer reaches the relay of the control plane by its public name, which the outside dns points at the real one
    hosts."127.0.0.1" = lib.mkIf (loginServer != null) [(lib.removePrefix "https://" loginServer)];

    # dnsmasq sends a udp answer through the interface its query arrived on, which for an address taken by the local route below is lo and reaches nothing; queries to any resolver go to its own address instead, and the reverse translation restores the one the host asked
    nftables = {
      enable = true;

      tables.resolvers = {
        family = "inet";

        content = ''
          chain prerouting {
            type nat hook prerouting priority dstnat;

            iifname eth1 meta l4proto { tcp, udp } th dport 53 dnat ip to 192.168.1.1
            iifname eth1 meta l4proto { tcp, udp } th dport 53 dnat ip6 to 2001:db8:1::1
          }
        '';
      };
    };

    interfaces.eth1 = {
      # the nfs servers the host mounts from, on its own link; after the address the test gives the machine, which stays its primary one
      ipv4.addresses = lib.mkAfter (map (share: {
          inherit (share) address;
          prefixLength = 32;
        })
        nfsShares);

      # the gateway hosts with a static ipv6 setup point at
      ipv6.addresses = [
        {
          address = "fe80::1";
          prefixLength = 64;
        }
      ];
    };
  };

  security.pki.certificateFiles = ["${certificateAuthority}/ca.crt"];

  services = {
    dnsmasq = {
      enable = true;

      resolveLocalQueries = false;

      settings = {
        interface = "eth1";

        # the world's own dns server holds the records; dnsmasq answers from the address each query went to
        server = ["127.0.0.1#5353"];
        no-resolv = true;
        cache-size = 0;

        dhcp-range = [
          "192.168.1.100,192.168.1.199"
          "::,constructor:eth1,ra-stateless"
        ];
        dhcp-option = [
          "option:router,192.168.1.1"
          "option:dns-server,192.168.1.1"
        ];
        dhcp-authoritative = true;

        enable-ra = true;
      };
    };

    # the control plane the host signs up with
    headscale = lib.mkIf (loginServer != null) {
      enable = true;

      address = "127.0.0.1";
      port = 8080;

      settings = {
        server_url = loginServer;

        dns = {
          magic_dns = false;

          override_local_dns = false;
        };

        derp = {
          server = {
            enabled = true;

            region_id = 999;
            stun_listen_addr = "0.0.0.0:3478";
          };

          urls = [];
        };
      };
    };

    # the home router the host maps its ports on
    miniupnpd = {
      enable = true;

      externalInterface = "eth0";
      internalIPs = ["eth1"];

      appendConfig = "ext_ip=80.100.100.1"; # it maps nothing behind a private or documentation address
    };

    nfs.server = {
      enable = nfsShares != [];

      exports = lib.concatMapStrings (share: "${share.path} *(rw,no_root_squash,no_subtree_check)\n") nfsShares;
    };

    tailscale = {
      enable = loginServer != null;

      disableUpstreamLogging = true;
    };
  };

  systemd = {
    tmpfiles.rules = map (share: "d ${share.path} 0777 - - -") nfsShares;

    services = {
      # packets the host sends to any address end up here
      any-address = {
        wantedBy = ["multi-user.target"];

        before = ["dnsmasq.service"];
        after = ["network-addresses-eth1.service"];
        requires = ["network-addresses-eth1.service"];

        path = [pkgs.iproute2];

        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };

        # only for packets coming in from the host, so replies to the host's own address still leave; a host with static addresses has them in its public network, so every address is on the link, ahead of the default route the test driver's network advertises
        script = ''
          ip -4 rule add iif eth1 lookup 100 priority 100
          ip -4 route add local 0.0.0.0/0 dev lo table 100
          ip -4 route add default dev eth1 metric 1

          ip -6 rule add iif eth1 lookup 100 priority 100
          ip -6 route add local ::/0 dev lo table 100
          ip -6 route add default dev eth1 metric 1
        '';
      };

      # the host's preauth key, under the prefix the control plane's configuration gives the host, and a peer the host sees there, as on the real tailnet
      tailnet = lib.mkIf (loginServer != null) {
        wantedBy = ["multi-user.target"];

        # not `requires`: the script restarts the control plane
        after = [
          # keep-sorted start
          "headscale.service"
          "tailscaled.service"
          # keep-sorted end
        ];
        wants = [
          # keep-sorted start
          "headscale.service"
          "tailscaled.service"
          # keep-sorted end
        ];

        path = with pkgs; [
          # keep-sorted start
          apacheHttpd
          config.services.headscale.package
          config.services.tailscale.package
          jq
          sqlite
          util-linux
          # keep-sorted end
        ];

        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };

        script = ''
          until user_id=$(runuser --user=${config.services.headscale.user} -- headscale users create servers --output json 2>/dev/null | jq --raw-output '.id'); do
            sleep 1
          done

          hash=$(htpasswd -bnBC 10 "" ${tailnetKey.secret} | cut --delimiter=: --fields=2)

          # reusable: the fresh vm, the upgraded one and the peer sign up with the same key
          runuser --user=${config.services.headscale.user} -- sqlite3 /var/lib/headscale/db.sqlite "INSERT INTO pre_auth_keys (key, prefix, hash, user_id, reusable, ephemeral, tags, created_at) VALUES (NULL, '${tailnetKey.preauthKeyPrefix}', '$hash', $user_id, 1, 0, '[]', datetime('now'))"

          tailscale up --reset --force-reauth --login-server=http://127.0.0.1:8080 --auth-key=hskey-auth-${tailnetKey.preauthKeyPrefix}-${tailnetKey.secret} --hostname=world

          # the control plane hands out the lowest free address after a start; the peer moves to the end of the range and signed-out devices hold the lower ones, so the host takes the address it has on the real tailnet
          systemctl stop headscale.service
          runuser --user=${config.services.headscale.user} -- sqlite3 /var/lib/headscale/db.sqlite "UPDATE nodes SET ipv4 = '100.127.255.254', ipv6 = 'fd7a:115c:a1e0:ffff:ffff:ffff:ffff:fffe'"
          for number in $(seq ${toString takenAddresses}); do
            runuser --user=${config.services.headscale.user} -- sqlite3 /var/lib/headscale/db.sqlite "INSERT INTO nodes (machine_key, node_key, disco_key, ipv4, ipv6, hostname, given_name, user_id, register_method, tags, created_at) VALUES ('mkey:' || lower(hex(randomblob(32))), 'nodekey:' || lower(hex(randomblob(32))), 'discokey:' || lower(hex(randomblob(32))), '100.64.0.$number', 'fd7a:115c:a1e0::$(printf %x $number)', 'device-$number', 'device-$number', $user_id, 'authkey', '[]', datetime('now'))"
          done
          systemctl start headscale.service
        '';
      };

      pebble = {
        wantedBy = ["multi-user.target"];

        environment = {
          # keep-sorted start
          PEBBLE_VA_NOSLEEP = "1";
          PEBBLE_WFE_NONCEREJECT = "0";
          # keep-sorted end
        };

        serviceConfig.ExecStart = "${lib.getExe pkgs.pebble} -config ${pkgs.writeText "pebble.json" (builtins.toJSON {
          pebble = {
            listenAddress = "127.0.0.1:14000";
            managementListenAddress = "127.0.0.1:15000";

            certificate = "${certificateAuthority}/pebble.crt";
            privateKey = "${certificateAuthority}/pebble.key";

            httpPort = 80;
            tlsPort = 443;
          };
        })} -dnsserver 127.0.0.1:5353";
      };

      # the servers telegram's own clients speak to, for the accounts the host is signed in to
      telegram = lib.mkIf (telegramAuthKeys != []) {
        wantedBy = ["multi-user.target"];

        environment.TELEGRAM_AUTH_KEYS = builtins.toJSON telegramAuthKeys;

        serviceConfig.ExecStart = "${lib.getExe (pkgs.python3.withPackages (ps: [
          (ps.buildPythonPackage {
            pname = "kurigram";
            inherit (kurigram) version;

            format = "wheel";

            src = pkgs.fetchurl {inherit (lib.head kurigram.wheels) url hash;};

            dependencies = with ps; [
              # keep-sorted start
              pyaes
              python-socks
              # keep-sorted end
            ];
          })
        ]))} ${./telegram.py}";
      };

      world = {
        wantedBy = ["multi-user.target"];

        after = ["any-address.service"];

        environment = {
          CERTIFICATE_AUTHORITY = certificateAuthority;

          ADDRESS_IPV4 = "192.168.1.1";
          ADDRESS_IPV6 = "2001:db8:1::1";

          # the tls of the control plane's name comes off here, its noise protocol runs inside
          TLS_TUNNELS = builtins.toJSON (lib.optionalAttrs (loginServer != null) {${lib.removePrefix "https://" loginServer} = "127.0.0.1:8080";});

          GITHUB_REPOSITORIES = builtins.toJSON githubRepositories;

          # let's encrypt's name leads to pebble, which keeps its directory under another path
          PROXY_ORIGINS = builtins.toJSON {
            "acme-v02.api.letsencrypt.org" = {
              url = "https://127.0.0.1:14000";

              paths."/directory" = "/dir";
            };
          };
        };

        serviceConfig.ExecStart = "${lib.getExe (pkgs.python3.withPackages (ps:
          with ps; [
            # keep-sorted start
            cryptography
            dnslib
            # keep-sorted end
          ]))} ${./world.py}";
      };
    };
  };
}
