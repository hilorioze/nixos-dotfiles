{
  # keep-sorted start
  config,
  lib,
  outputs,
  pkgs,
  # keep-sorted end
  ...
}: let
  cfg = config.services.headscale;

  agentboxes = outputs.nixosConfigurations.se0.config.virtualisation.agentbox;

  agentboxTags = lib.mapAttrsToList (name: _machine: "tag:agentbox-${name}") agentboxes.machines;

  headscaleFqdn = lib.removePrefix "https://" cfg.settings.server_url;

  tailnetDnsAddresses = [
    "100.64.0.1"
    "fd7a:115c:a1e0::1"
  ];
in {
  sops.secrets = let
    headscaleSecret = {
      owner = config.services.headscale.user;

      restartUnits = ["headscale.service"];
    };

    preauthKeySecret.restartUnits = ["headscale-setup.service"];
  in
    {
      # keep-sorted start
      "services/headscale/control-plane/private-key" = headscaleSecret;
      "services/headscale/derp/private-key" = headscaleSecret;
      # keep-sorted end
    }
    // lib.mapAttrs' (name: _device: lib.nameValuePair "services/headscale/preauth-keys/${name}/bcrypt-hash" preauthKeySecret) config.networking.tailnet.devices
    // lib.mapAttrs' (name: _machine: lib.nameValuePair "services/headscale/preauth-keys/agentbox-${name}/bcrypt-hash" preauthKeySecret) agentboxes.machines;

  networking = {
    firewall.allowedUDPPorts = [3478]; # DERP's STUN

    # to generate a preauth key:
    #
    # prefix=$(head -c 12 /dev/urandom | base64 -w0 | tr '+/' '-_' | tr -d '=' | head -c 12)
    # secret=$(head -c 64 /dev/urandom | base64 -w0 | tr '+/' '-_' | tr -d '=' | head -c 64)
    #
    # hash=$(, htpasswd -bnBC 10 "" "$secret" | cut -d: -f2)
    #
    # printf 'hskey-auth-%s-%s\n' "$prefix" "$secret"
    # printf 'prefix (`networking.tailnet.devices`): %s\nbcrypt-hash (sops): %s\n' "$prefix" "$hash"
    tailnet.devices = {
      # keep-sorted start block=yes newline_separated=yes
      alex = {
        user = "home";

        preauthKeyPrefix = "Kcwr0qyWtfKk";
      };

      cex = {
        user = "servers";

        preauthKeyPrefix = "TdFEFr_3LCCw";

        tagged = true;
      };

      cex-nixos = {
        user = "servers";

        preauthKeyPrefix = "GZ1kAaJno1fk";

        tagged = true;
      };

      danil = {
        user = "danil";

        preauthKeyPrefix = "glX42okPf4g2";

        shared = true; # each computer registers a node of its own
        ephemeral = false; # a computer back from sleep or a reboot stays signed in
      };

      de0 = {
        user = "servers";

        preauthKeyPrefix = "_4UUyKD2QcfA";

        tagged = true;
      };

      deployer = {
        user = "deployer";

        preauthKeyPrefix = "5c1CUxfdrFZt";

        tagged = true;
        shared = true; # each ci run registers a node of its own
      };

      fakesynology = {
        user = "servers";

        preauthKeyPrefix = "Q76i7ehmgJ3v";

        tagged = true;
      };

      fakesynology-nixos = {
        user = "servers";

        preauthKeyPrefix = "l9TH_8LJuAQy";

        tagged = true;
      };

      guests = {
        user = "guests";

        preauthKeyPrefix = "EGVD7hSFa9ZJ";

        shared = true; # no stale devices pile up
      };

      hel0 = {
        user = "servers";

        preauthKeyPrefix = "YrADscVk6m_b";

        tagged = true;
      };

      hilonix = {
        user = "home";

        preauthKeyPrefix = "zJHhX5mIU1gX";

        tagged = true;
      };

      lelonix = {
        user = "home";

        preauthKeyPrefix = "B5unBUrzScHS";

        tagged = true;
      };

      philone = {
        user = "home";

        preauthKeyPrefix = "OnH0J-BnUJOp";
      };

      puest = {
        user = "home";

        preauthKeyPrefix = "DK-DKLNZ_8aj";
      };

      rhilone = {
        user = "home";

        preauthKeyPrefix = "9FVXv0vVIjXL";

        published = true;
      };

      se0 = {
        user = "servers";

        preauthKeyPrefix = "0RS5aYCTIsyL";

        tagged = true;
      };

      tab8 = {
        user = "home";

        preauthKeyPrefix = "Y9xPOWo5CcbF";
      };
      # keep-sorted end
    };
  };

  services = {
    coredns.config = let
      domain = config.networking.domain;

      tailnetDomain = cfg.settings.dns.base_domain;

      tailnetServerNodeNames = lib.attrNames (lib.filterAttrs (_: device: device.published) config.networking.tailnet.devices);
    in
      lib.mkAfter ''
        (tailnet) {
          bind ${lib.concatStringsSep " " tailnetDnsAddresses}
        }

        ${domain} {
          import tailnet

          view tailnet-resolution {
            # keep the headscale control plane on public dns; tailscaled dials the control plane outside the tailnet
            expr type() in ['A', 'AAAA', 'ANY'] && name() != '${headscaleFqdn}.'
          }

          # `de0.${domain}` -> `de0.${tailnetDomain}`
          ${lib.concatMapStringsSep "\n" (
            hostName: "rewrite stop name exact ${hostName}.${domain}. ${hostName}.${tailnetDomain}."
          )
          tailnetServerNodeNames}

          # `hilorioze.${agentboxes.domain}` -> `agentbox-hilorioze.${tailnetDomain}`
          ${lib.concatMapStringsSep "\n" (
            name: "rewrite stop name exact ${name}.${agentboxes.domain}. agentbox-${name}.${tailnetDomain}."
          )
          (lib.attrNames agentboxes.machines)}

          # `grafana.${domain}` -> CNAME (public dns) `se0.${domain}` -> `se0.${tailnetDomain}`
          ${lib.concatMapStringsSep "\n" (
            hostName: "rewrite continue cname exact ${hostName}.${domain}. ${hostName}.${tailnetDomain}."
          )
          tailnetServerNodeNames}

          forward ${tailnetDomain}. 100.100.100.100

          import upstream
        }

        . {
          import tailnet

          forward ${tailnetDomain}. 100.100.100.100

          import upstream
        }
      '';

    headscale = {
      enable = true;

      settings = {
        server_url = "https://hs.${config.networking.domain}";

        noise.private_key_path = config.sops.secrets."services/headscale/control-plane/private-key".path;

        policy.path = pkgs.writeText "policy.hujson" (builtins.toJSON {
          groups = {
            # keep-sorted start
            "group:guests" = ["guests@"];
            "group:home" = ["home@"];
            "group:servers" = ["servers@"];
            # keep-sorted end
          };

          tagOwners = lib.genAttrs (lib.mapAttrsToList (name: _device: "tag:${name}") (lib.filterAttrs (_: device: device.tagged) config.networking.tailnet.devices) ++ agentboxTags) (_: []);

          acls = let
            # the trusted computers of the home
            homeTags = lib.mapAttrsToList (name: _device: "tag:${name}") (lib.filterAttrs (_: device: device.user == "home" && device.tagged) config.networking.tailnet.devices);
          in [
            # all clients can reach hel0 on port 53 for split dns
            {
              action = "accept";

              src = ["*"];

              dst = ["tag:hel0:53"];
            }

            # everyone can reach everyone on port 4444
            {
              action = "accept";

              src = ["*"];

              dst = ["*:4444"];
            }

            # se0 (prometheus, gatus) scrapes node-exporter on other hosts
            {
              action = "accept";

              src = ["tag:se0"];

              dst = [
                # keep-sorted start
                "tag:cex-nixos:9100"
                "tag:de0:9100"
                "tag:fakesynology-nixos:9100"
                "tag:hel0:9100"
                # keep-sorted end
              ];
            }

            # se0 (gatus) checks the lan dns servers
            {
              action = "accept";

              src = ["tag:se0"];

              dst = [
                # keep-sorted start
                "tag:cex-nixos:53"
                "tag:fakesynology-nixos:53"
                # keep-sorted end
              ];
            }

            # se0 (prometheus) scrapes snmp-exporter on fakesynology and cex
            {
              action = "accept";

              src = ["tag:se0"];

              dst = [
                # keep-sorted start
                "tag:cex:9116"
                "tag:fakesynology:9116"
                # keep-sorted end
              ];
            }

            # se0 (traefik) publishes dsm
            {
              action = "accept";

              src = ["tag:se0"];

              dst = [
                # keep-sorted start numeric=yes
                "tag:cex:80"
                "tag:cex:5001"
                "tag:fakesynology:80"
                "tag:fakesynology:5001"
                # keep-sorted end
              ];
            }

            # se0 (gatus) checks the services at home
            {
              action = "accept";

              src = ["tag:se0"];

              dst = [
                # keep-sorted start numeric=yes
                "tag:cex-nixos:443"
                "tag:fakesynology-nixos:443"
                "tag:fakesynology-nixos:6346"
                # keep-sorted end
              ];
            }

            # se0 (prometheus) scrapes hilot on hel0
            {
              action = "accept";

              src = ["tag:se0"];

              dst = ["tag:hel0:9101-9106"];
            }

            # hilot on hel0 downloads through the proxies at home
            {
              action = "accept";

              src = ["tag:hel0"];

              dst = [
                # keep-sorted start
                "tag:cex-nixos:3128"
                "tag:fakesynology-nixos:3128"
                # keep-sorted end
              ];
            }

            # agentbox browsers go out through the socks proxies at home
            {
              action = "accept";

              src = agentboxTags;

              dst = [
                # keep-sorted start
                "tag:cex-nixos:1080"
                "tag:fakesynology-nixos:1080"
                # keep-sorted end
              ];
            }

            # hilorioze's agentbox receives the claude code memory straight from the desktops while they are on
            {
              action = "accept";

              src = ["tag:agentbox-hilorioze"];

              dst = [
                # keep-sorted start
                "tag:hilonix:22000"
                "tag:lelonix:22000"
                # keep-sorted end
              ];
            }

            # agentboxes and hilot on hel0 take the cookies of the shared logins from the cookie browsers at home
            {
              action = "accept";

              src = agentboxTags ++ ["tag:hel0"];

              dst = [
                # keep-sorted start
                "tag:cex-nixos:443"
                "tag:fakesynology-nixos:443"
                # keep-sorted end
              ];
            }

            # the hosts back up to the restic servers at home
            {
              action = "accept";

              src = lib.mapAttrsToList (_: host: "tag:${host.config.networking.hostName}") (lib.filterAttrs (_: host: host.config.services.restic.backups != {}) outputs.nixosConfigurations);

              dst = lib.mapAttrsToList (_: host: "tag:${host.config.networking.hostName}:443") (lib.filterAttrs (_: host: host.config.services.restic.server.enable) outputs.nixosConfigurations);
            }

            # the nodes of the garage cluster replicate to each other
            (let
              garageHosts = lib.filterAttrs (_: host: host.config.services.garage.enable && host.config.services.garage.settings.replication_factor > 1) outputs.nixosConfigurations;
            in {
              action = "accept";

              src = lib.mapAttrsToList (_: host: "tag:${host.config.networking.hostName}") garageHosts;

              dst = lib.mapAttrsToList (_: host: "tag:${host.config.networking.hostName}:${lib.last (lib.splitString ":" host.config.services.garage.settings.rpc_bind_addr)}") garageHosts;
            })

            # the sleep proxies tell each other which of them took a sleeping host's node
            (let
              proxyTags = lib.mapAttrsToList (_: host: "tag:${host.config.networking.hostName}") (lib.filterAttrs (_: host: host.config.networking.sleepProxy.priority != null) outputs.nixosConfigurations);
            in {
              action = "accept";

              src = proxyTags;

              dst = map (tag: "${tag}:${toString config.networking.wakeOnDemand.sleepAnnouncementPort}") proxyTags;
            })

            # agentboxes reach each other through the tailnet; se0's bridge keeps them apart
            {
              action = "accept";

              src = agentboxTags;

              dst = map (tag: "${tag}:*") agentboxTags;
            }

            # home devices can reach all nodes and internet via exit nodes
            {
              action = "accept";

              src = ["group:home"] ++ homeTags;

              dst = [
                # keep-sorted start
                "*:*"
                "autogroup:internet:*"
                # keep-sorted end
              ];
            }

            # guests can reach other guests and the home computers
            {
              action = "accept";

              src = ["group:guests"];

              dst = map (target: "${target}:*") (["group:guests"] ++ homeTags);
            }

            # deployer can ssh to all deployable nodes
            {
              action = "accept";

              src = ["tag:deployer"];

              dst = ["group:servers:22"] ++ map (name: "tag:${name}:22") (lib.attrNames outputs.deploy.nodes);
            }

            # everyone can reach the ports the servers open to the internet; split dns sends tailnet clients to their tailnet addresses
            {
              action = "accept";

              src = ["*"];

              dst =
                lib.mapAttrsToList (name: _: let
                  inherit (outputs.nixosConfigurations.${name}.config.networking) firewall;
                in "tag:${name}:${lib.concatMapStringsSep "," toString (lib.unique (firewall.allowedTCPPorts ++ firewall.allowedUDPPorts))}") (lib.importJSON ../../../servers.json);
            }
          ];

          grants = [
            # the substitutes of the hosts with wake-on-demand on the sleep proxies send magic packets through any node
            {
              # the policy knows an untagged device only by its user
              src = lib.mapAttrsToList (name: device:
                if device.tagged
                then "tag:${name}"
                else "${device.user}@") (lib.filterAttrs (name: _: outputs.nixosConfigurations.${name}.config.networking.wakeOnDemand.triggers or [] != []) config.networking.tailnet.devices);

              dst = ["*"];

              app."https://tailscale.com/cap/wake-on-lan" = [{}];
            }

            # danil goes out to the internet only through the exit nodes at home
            {
              src = ["danil@"];

              dst = ["autogroup:internet"];

              via = [
                # keep-sorted start
                "tag:cex-nixos"
                "tag:fakesynology-nixos"
                # keep-sorted end
              ];

              ip = ["*"];
            }
          ];

          nodeAttrs = [
            # drop the 3s disco heartbeats on active connections; they keep phones awake
            {
              target = ["*"];

              attr = ["silent-disco"];
            }
          ];

          autoApprovers.exitNode = lib.mapAttrsToList (_: host: "tag:${host.config.networking.hostName}") (lib.filterAttrs (_: host: lib.elem "--advertise-exit-node" host.config.services.tailscale.extraUpFlags) outputs.nixosConfigurations);
        });

        derp = {
          urls = []; # russian dpi freezes connections to tailscale's public relays, so clients get only ours

          server = {
            enabled = true;

            region_id = 999;
            region_code = "hs-hel0";
            region_name = "Headscale Helsinki";

            stun_listen_addr = "0.0.0.0:3478";

            # let clients dial the relay without resolving its name
            inherit ((lib.importJSON ../../../servers.json).${config.networking.hostName}) ipv4 ipv6;

            private_key_path = config.sops.secrets."services/headscale/derp/private-key".path;
          };
        };

        dns = {
          base_domain = "internal";

          nameservers.split = {
            # use the control plane's coredns
            ${config.networking.domain} = tailnetDnsAddresses;

            # avoid dns deadlock during control plane reconnection
            ${headscaleFqdn} = [
              "1.1.1.1"
              "1.0.0.1"
            ];
          };

          # don't override clients' default dns; use coredns only for `${config.networking.domain}`
          override_local_dns = false;
        };
      };
    };

    traefik.dynamicConfigOptions.http = {
      routers.headscale = {
        entryPoints = ["https"];
        rule = "Host(`hs.${config.networking.domain}`)";

        service = "headscale";
      };

      services.headscale.loadBalancer.servers = [{url = "http://127.0.0.1:${toString cfg.port}";}];
    };
  };

  systemd.services = {
    # wait for tailnet addresses before binding coredns
    coredns = {
      after = ["tailscale-online.target"];
      wants = ["tailscale-online.target"];
    };

    headscale = {
      after = ["sops-nix.service"];
      wants = ["sops-nix.service"];
    };

    headscale-setup = {
      wantedBy = ["multi-user.target"];

      after = [
        # keep-sorted start
        "headscale.service"
        "sops-nix.service"
        # keep-sorted end
      ];

      wants = ["sops-nix.service"];
      requires = ["headscale.service"];

      serviceConfig = {
        Type = "oneshot";

        RemainAfterExit = "yes";
      };

      script = ''
        headscale_cmd="${lib.getExe cfg.package} --config ${cfg.configFile}"

        sqlite_cmd() {
          ${lib.getExe pkgs.sqlite} -cmd '.timeout 10000' ${cfg.settings.database.sqlite.path} \
            "$@"
        }

        ensure_user() {
          local user_name=$1

          local user_id=$($headscale_cmd users list --output json --name $user_name 2>/dev/null | ${lib.getExe pkgs.jq} --raw-output '.[0].id // empty') # a missing user lists as `null`

          if [[ -n $user_id ]]; then
            echo $user_id
          else
            $headscale_cmd users create $user_name --output json 2>/dev/null | ${lib.getExe pkgs.jq} --raw-output '.id'
          fi
        }

        declare -A user_ids
        for user in ${lib.concatStringsSep " " (lib.unique (lib.mapAttrsToList (_: device: device.user) config.networking.tailnet.devices ++ ["agentboxes"]))}; do
          user_ids[$user]=$(ensure_user $user)
        done

        reconcile_preauth_key() {
          local user_id=$1
          local preauth_key_prefix=$2
          local preauth_key_hash_path=$3
          local node_tags=$4
          local is_preauth_key_reusable=$5
          local is_node_ephemeral=$6 # if set then nodes registered through this key become ephemeral (auto-deleted after 2 min offline)

          local preauth_key_hash=$(<$preauth_key_hash_path)

          local preauth_key_exists=$(sqlite_cmd "SELECT EXISTS(SELECT 1 FROM pre_auth_keys WHERE prefix = '$preauth_key_prefix' LIMIT 1)")

          if [[ $preauth_key_exists == 1 ]]; then
            sqlite_cmd "UPDATE pre_auth_keys SET hash = '$preauth_key_hash', user_id = $user_id, reusable = $is_preauth_key_reusable, ephemeral = $is_node_ephemeral, tags = '$node_tags' WHERE prefix = '$preauth_key_prefix'"
          else
            sqlite_cmd "INSERT INTO pre_auth_keys (key, prefix, hash, user_id, reusable, ephemeral, tags, created_at) VALUES (NULL, '$preauth_key_prefix', '$preauth_key_hash', $user_id, $is_preauth_key_reusable, $is_node_ephemeral, '$node_tags', datetime('now'))"
          fi

          sqlite_cmd "SELECT id FROM pre_auth_keys WHERE prefix = '$preauth_key_prefix' LIMIT 1"
        }

        ensure_preauth_key_used() {
          local key_id=$1

          local node_exists=$(sqlite_cmd "SELECT EXISTS(SELECT 1 FROM nodes WHERE auth_key_id = '$key_id' LIMIT 1)")

          if [[ $node_exists == 1 ]]; then
            sqlite_cmd "UPDATE pre_auth_keys SET used = 1 WHERE id = '$key_id' AND used = 0"
          fi
        }

        get_node_id_by_key_id() {
          local key_id=$1

          sqlite_cmd "SELECT nodes.id FROM nodes WHERE auth_key_id = '$key_id' LIMIT 1"
        }

        set_node_tags_by_node_id() {
          local node_id=$1
          shift

          if [[ -n $node_id ]]; then
            $headscale_cmd nodes tag --identifier $node_id --tags "$@"
          fi
        }

        rename_node_by_node_id() {
          local node_id=$1
          local new_node_name=$2

          if [[ -n $node_id && $(sqlite_cmd "SELECT given_name FROM nodes WHERE id = $node_id") != "$new_node_name" ]]; then
            $headscale_cmd nodes rename --identifier $node_id $new_node_name
          fi
        }

        # a device of its own keeps its tag and name once registered: the key's tags apply only at registration, and a device may send another hostname, as ios sends `localhost`
        reconcile_device() {
          local name=$1
          local user=$2
          local preauth_key_prefix=$3
          local preauth_key_hash_path=$4
          local is_tagged=$5
          local is_shared=$6
          local is_ephemeral=$7

          local node_tags='[]'
          if [[ $is_tagged == true ]]; then
            node_tags="[\"tag:$name\"]"
          fi

          local key_id=$(reconcile_preauth_key ''${user_ids[$user]} $preauth_key_prefix $preauth_key_hash_path "$node_tags" $is_shared $is_ephemeral) # unquoted, the brackets of the json would expand as a glob

          if [[ $is_shared == true ]]; then
            return
          fi

          ensure_preauth_key_used $key_id

          local node_id=$(get_node_id_by_key_id $key_id)

          if [[ $is_tagged == true ]]; then
            set_node_tags_by_node_id "$node_id" tag:$name
          fi

          rename_node_by_node_id "$node_id" $name
        }

        ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: device: "reconcile_device ${name} ${device.user} ${device.preauthKeyPrefix} ${config.sops.secrets."services/headscale/preauth-keys/${name}/bcrypt-hash".path} ${lib.boolToString device.tagged} ${lib.boolToString device.shared} ${lib.boolToString device.ephemeral}") config.networking.tailnet.devices)}

        # every agentbox of se0, tagged by its name
        ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: machine: "reconcile_device agentbox-${name} agentboxes ${machine.preauthKeyPrefix} ${config.sops.secrets."services/headscale/preauth-keys/agentbox-${name}/bcrypt-hash".path} true false false") agentboxes.machines)}
      '';
    };
  };
}
