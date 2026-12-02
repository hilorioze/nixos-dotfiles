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

  agentboxes = outputs.nixosConfigurations.de0.config.virtualisation.agentbox;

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
      # to generate preauth-key:
      #
      # prefix=$(head -c 12 /dev/urandom | base64 -w0 | tr '+/' '-_' | tr -d '=' | head -c 12)
      # secret=$(head -c 64 /dev/urandom | base64 -w0 | tr '+/' '-_' | tr -d '=' | head -c 64)
      #
      # hash=$(, htpasswd -bnBC 10 "" "$secret" | cut -d: -f2)
      #
      # printf 'hskey-auth-%s-%s\n' "$prefix" "$secret"
      # printf 'prefix (`headscale-setup`): %s\nbcrypt-hash (sops): %s\n' "$prefix" "$hash"

      # keep-sorted start
      "services/headscale/control-plane/private-key" = headscaleSecret;
      "services/headscale/derp/private-key" = headscaleSecret;
      "services/headscale/preauth-keys/alex/bcrypt-hash" = preauthKeySecret;
      "services/headscale/preauth-keys/cex-nixos/bcrypt-hash" = preauthKeySecret;
      "services/headscale/preauth-keys/cex/bcrypt-hash" = preauthKeySecret;
      "services/headscale/preauth-keys/de0/bcrypt-hash" = preauthKeySecret;
      "services/headscale/preauth-keys/deployer/bcrypt-hash" = preauthKeySecret;
      "services/headscale/preauth-keys/fakesynology-nixos/bcrypt-hash" = preauthKeySecret;
      "services/headscale/preauth-keys/fakesynology/bcrypt-hash" = preauthKeySecret;
      "services/headscale/preauth-keys/guests/bcrypt-hash" = preauthKeySecret;
      "services/headscale/preauth-keys/hel0/bcrypt-hash" = preauthKeySecret;
      "services/headscale/preauth-keys/hilonix/bcrypt-hash" = preauthKeySecret;
      "services/headscale/preauth-keys/lelonix/bcrypt-hash" = preauthKeySecret;
      "services/headscale/preauth-keys/philone/bcrypt-hash" = preauthKeySecret;
      "services/headscale/preauth-keys/puest/bcrypt-hash" = preauthKeySecret;
      "services/headscale/preauth-keys/rhilone/bcrypt-hash" = preauthKeySecret;
      # keep-sorted end
    }
    // lib.mapAttrs' (name: _machine: lib.nameValuePair "services/headscale/preauth-keys/agentbox-${name}/bcrypt-hash" preauthKeySecret) agentboxes.machines;

  networking.firewall.allowedUDPPorts = [3478]; # DERP's STUN

  services = {
    coredns.config = let
      domain = config.networking.domain;

      tailnetDomain = cfg.settings.dns.base_domain;

      tailnetServerNodeNames = [
        # keep-sorted start
        "cex"
        "cex-nixos"
        "de0"
        "fakesynology"
        "fakesynology-nixos"
        "hel0"
        "hilonix"
        "lelonix"
        "rhilone"
        # keep-sorted end
      ];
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

          # `grafana.${domain}` -> CNAME (public dns) `de0.${domain}` -> `de0.${tailnetDomain}`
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

      package = pkgs.unstablePkgs.headscale; # tailscale android crashes from duplicate self-node peers on older version (https://github.com/tailscale/tailscale/issues/20767)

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

          tagOwners =
            {
              # keep-sorted start
              "tag:cex" = [];
              "tag:cex-nixos" = [];
              "tag:de0" = [];
              "tag:deployer" = [];
              "tag:fakesynology" = [];
              "tag:fakesynology-nixos" = [];
              "tag:hel0" = [];
              "tag:hilonix" = [];
              "tag:lelonix" = [];
              # keep-sorted end
            }
            // lib.genAttrs agentboxTags (_: []);

          acls = [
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

            # everyone can play mud on de0; split dns sends tailnet clients to its tailnet address
            {
              action = "accept";

              src = ["*"];

              dst = ["tag:de0:4000"];
            }

            # de0 (prometheus, gatus) scrapes node-exporter on other hosts
            {
              action = "accept";

              src = ["tag:de0"];

              dst = [
                # keep-sorted start
                "tag:cex-nixos:9100"
                "tag:fakesynology-nixos:9100"
                "tag:hel0:9100"
                # keep-sorted end
              ];
            }

            # de0 (gatus) checks the lan dns servers
            {
              action = "accept";

              src = ["tag:de0"];

              dst = [
                # keep-sorted start
                "tag:cex-nixos:53"
                "tag:fakesynology-nixos:53"
                # keep-sorted end
              ];
            }

            # de0 (prometheus) scrapes snmp-exporter on fakesynology and cex
            {
              action = "accept";

              src = ["tag:de0"];

              dst = [
                # keep-sorted start
                "tag:cex:9116"
                "tag:fakesynology:9116"
                # keep-sorted end
              ];
            }

            # hel0 mailserver reaches authentik's ldaps on de0
            {
              action = "accept";

              src = ["tag:hel0"];

              dst = ["tag:de0:6636"];
            }

            # de0 reaches the https services of hel0: gatus checks them, hermes goes through the bot api server
            {
              action = "accept";

              src = ["tag:de0"];

              dst = ["tag:hel0:443"];
            }

            # de0 (gatus) checks mailserver health on hel0
            {
              action = "accept";

              src = ["tag:de0"];

              dst = [
                # keep-sorted start
                "tag:hel0:4190"
                "tag:hel0:465"
                "tag:hel0:993"
                # keep-sorted end
              ];
            }

            # de0 (gatus) checks the services at home
            {
              action = "accept";

              src = ["tag:de0"];

              dst = [
                # keep-sorted start numeric=yes
                "tag:cex-nixos:443"
                "tag:fakesynology-nixos:443"
                "tag:fakesynology-nixos:6346"
                # keep-sorted end
              ];
            }

            # de0 (prometheus) scrapes hilot on hel0
            {
              action = "accept";

              src = ["tag:de0"];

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

            # fluent-bit on all monitored hosts pushes logs to loki on de0
            {
              action = "accept";

              src = [
                # keep-sorted start
                "tag:cex-nixos"
                "tag:fakesynology-nixos"
                "tag:hel0"
                # keep-sorted end
              ];

              dst = ["tag:de0:3100"];
            }

            # traefik on the other hosts asks authentik's embedded outpost on de0 whether a request may pass
            {
              action = "accept";

              src = [
                # keep-sorted start
                "tag:cex-nixos"
                "tag:fakesynology-nixos"
                "tag:hel0"
                # keep-sorted end
              ];

              dst = ["tag:de0:9443"];
            }

            # agentboxes reach each other through the tailnet; de0's bridge keeps them apart
            {
              action = "accept";

              src = agentboxTags;

              dst = map (tag: "${tag}:*") agentboxTags;
            }

            # home devices can reach all nodes and internet via exit nodes
            {
              action = "accept";

              src = ["group:home" "tag:hilonix" "tag:lelonix"];

              dst = [
                # keep-sorted start
                "*:*"
                "autogroup:internet:*"
                # keep-sorted end
              ];
            }

            # guests can reach other guests, hilonix and lelonix
            {
              action = "accept";

              src = ["group:guests"];

              dst = [
                # keep-sorted start
                "group:guests:*"
                "tag:hilonix:*"
                "tag:lelonix:*"
                # keep-sorted end
              ];
            }

            # deployer can ssh to all deployable nodes
            {
              action = "accept";

              src = ["tag:deployer"];

              dst = [
                # keep-sorted start
                "group:servers:22"
                "tag:cex-nixos:22"
                "tag:de0:22"
                "tag:fakesynology-nixos:22"
                "tag:hel0:22"
                "tag:hilonix:22"
                "tag:lelonix:22"
                # keep-sorted end
              ];
            }

            # everyone can reach niks3 on de0 over https
            {
              action = "accept";

              src = ["*"];

              dst = ["tag:de0:443"];
            }

            # everyone can reach factorio server on hel0
            {
              action = "accept";

              src = ["*"];

              dst = ["tag:hel0:${toString config.services.factorio.port}"];
            }
          ];

          grants = [
            # hilonix and lelonix can send magic packets through any node
            {
              src = [
                # keep-sorted start
                "tag:hilonix"
                "tag:lelonix"
                # keep-sorted end
              ];

              dst = ["*"];

              app."https://tailscale.com/cap/wake-on-lan" = [{}];
            }
          ];

          autoApprovers.exitNode = [
            # keep-sorted start
            "tag:cex-nixos"
            "tag:de0"
            "tag:fakesynology-nixos"
            "tag:hel0"
            # keep-sorted end
          ];
        });

        derp.server = {
          enabled = true;

          region_id = 999;
          region_code = "hs-hel0";
          region_name = "Headscale Helsinki";

          stun_listen_addr = "0.0.0.0:3478";

          private_key_path = config.sops.secrets."services/headscale/derp/private-key".path;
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
      after = ["tailscaled-autoconnect.service"];
      wants = ["tailscaled-autoconnect.service"];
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

          local user_json=$($headscale_cmd users list --output json --name $user_name 2>/dev/null)

          if [[ -n $user_json && $user_json != "[]" ]]; then
            ${lib.getExe pkgs.jq} --raw-output '.[0].id' <<<$user_json
          else
            $headscale_cmd users create $user_name --output json 2>/dev/null | ${lib.getExe pkgs.jq} --raw-output '.id'
          fi
        }

        # keep-sorted start
        agentboxes_id=$(ensure_user agentboxes)
        deployer_id=$(ensure_user deployer)
        guests_id=$(ensure_user guests)
        home_id=$(ensure_user home)
        servers_id=$(ensure_user servers)
        # keep-sorted end

        reconcile_preauth_key() {
          local user_id=$1
          local preauth_key_prefix=$2
          local preauth_key_hash_path=$3
          local node_tags=''${4:-[]}
          local is_preauth_key_reusable=''${5:-0}
          local is_node_ephemeral=''${6:-0} # if set then nodes registered through this key become ephemeral (auto-deleted after 2 min offline)

          local preauth_key_hash=$(<$preauth_key_hash_path)

          local preauth_key_exists=$(sqlite_cmd "SELECT EXISTS(SELECT 1 FROM pre_auth_keys WHERE prefix = '$preauth_key_prefix' LIMIT 1)")

          if [[ $preauth_key_exists == 1 ]]; then
            sqlite_cmd "UPDATE pre_auth_keys SET hash = '$preauth_key_hash', user_id = $user_id, reusable = $is_preauth_key_reusable, ephemeral = $is_node_ephemeral, tags = '$node_tags' WHERE prefix = '$preauth_key_prefix'"
          else
            sqlite_cmd "INSERT INTO pre_auth_keys (key, prefix, hash, user_id, reusable, ephemeral, tags, created_at) VALUES (NULL, '$preauth_key_prefix', '$preauth_key_hash', $user_id, $is_preauth_key_reusable, $is_node_ephemeral, '$node_tags', datetime('now'))"
          fi

          sqlite_cmd "SELECT id FROM pre_auth_keys WHERE prefix = '$preauth_key_prefix' LIMIT 1"
        }

        # keep-sorted start block=yes newline_separated=true by_regex=services/headscale/([^/]+)/
        alex_key_id=$(reconcile_preauth_key $home_id \
          Kcwr0qyWtfKk \
          ${config.sops.secrets."services/headscale/preauth-keys/alex/bcrypt-hash".path})

        cex_key_id=$(reconcile_preauth_key $servers_id \
          TdFEFr_3LCCw \
          ${config.sops.secrets."services/headscale/preauth-keys/cex/bcrypt-hash".path} \
          '["tag:cex"]')

        cex_nixos_key_id=$(reconcile_preauth_key $servers_id \
          GZ1kAaJno1fk \
          ${config.sops.secrets."services/headscale/preauth-keys/cex-nixos/bcrypt-hash".path} \
          '["tag:cex-nixos"]')

        de0_key_id=$(reconcile_preauth_key $servers_id \
          _4UUyKD2QcfA \
          ${config.sops.secrets."services/headscale/preauth-keys/de0/bcrypt-hash".path} \
          '["tag:de0"]')

        deployer_key_id=$(reconcile_preauth_key $deployer_id \
          5c1CUxfdrFZt \
          ${config.sops.secrets."services/headscale/preauth-keys/deployer/bcrypt-hash".path} \
          '["tag:deployer"]' \
          1 \
          1) # reusable and ephemeral (for ephemeral ci runners)

        fakesynology_key_id=$(reconcile_preauth_key $servers_id \
          Q76i7ehmgJ3v \
          ${config.sops.secrets."services/headscale/preauth-keys/fakesynology/bcrypt-hash".path} \
          '["tag:fakesynology"]')

        fakesynology_nixos_key_id=$(reconcile_preauth_key $servers_id \
          l9TH_8LJuAQy \
          ${config.sops.secrets."services/headscale/preauth-keys/fakesynology-nixos/bcrypt-hash".path} \
          '["tag:fakesynology-nixos"]')

        guests_key_id=$(reconcile_preauth_key $guests_id \
          EGVD7hSFa9ZJ \
          ${config.sops.secrets."services/headscale/preauth-keys/guests/bcrypt-hash".path} \
          '[]' \
          1 \
          1) # reusable and ephemeral (no stale device accumulation)

        hel0_key_id=$(reconcile_preauth_key $servers_id \
          YrADscVk6m_b \
          ${config.sops.secrets."services/headscale/preauth-keys/hel0/bcrypt-hash".path} \
          '["tag:hel0"]')

        hilonix_key_id=$(reconcile_preauth_key $home_id \
          zJHhX5mIU1gX \
          ${config.sops.secrets."services/headscale/preauth-keys/hilonix/bcrypt-hash".path} \
          '["tag:hilonix"]')

        lelonix_key_id=$(reconcile_preauth_key $home_id \
          B5unBUrzScHS \
          ${config.sops.secrets."services/headscale/preauth-keys/lelonix/bcrypt-hash".path} \
          '["tag:lelonix"]')

        philone_key_id=$(reconcile_preauth_key $home_id \
          OnH0J-BnUJOp \
          ${config.sops.secrets."services/headscale/preauth-keys/philone/bcrypt-hash".path})

        puest_key_id=$(reconcile_preauth_key $home_id \
          DK-DKLNZ_8aj \
          ${config.sops.secrets."services/headscale/preauth-keys/puest/bcrypt-hash".path})

        rhilone_key_id=$(reconcile_preauth_key $home_id \
          9FVXv0vVIjXL \
          ${config.sops.secrets."services/headscale/preauth-keys/rhilone/bcrypt-hash".path})
        # keep-sorted end

        ensure_preauth_key_used() {
          local key_id=$1

          local node_exists=$(sqlite_cmd "SELECT EXISTS(SELECT 1 FROM nodes WHERE auth_key_id = '$key_id' LIMIT 1)")

          if [[ $node_exists == 1 ]]; then
            sqlite_cmd "UPDATE pre_auth_keys SET used = 1 WHERE id = '$key_id' AND used = 0"
          fi
        }

        # mark preauth keys as used if nodes are already registered via them
        # keep-sorted start
        ensure_preauth_key_used $alex_key_id
        ensure_preauth_key_used $cex_key_id
        ensure_preauth_key_used $cex_nixos_key_id
        ensure_preauth_key_used $de0_key_id
        ensure_preauth_key_used $fakesynology_key_id
        ensure_preauth_key_used $fakesynology_nixos_key_id
        ensure_preauth_key_used $hel0_key_id
        ensure_preauth_key_used $hilonix_key_id
        ensure_preauth_key_used $lelonix_key_id
        ensure_preauth_key_used $philone_key_id
        ensure_preauth_key_used $puest_key_id
        ensure_preauth_key_used $rhilone_key_id
        # keep-sorted end

        get_node_id_by_key_id() {
          local key_id=$1

          sqlite_cmd "SELECT nodes.id FROM nodes WHERE auth_key_id = '$key_id' LIMIT 1"
        }

        # keep-sorted start
        alex_node_id=$(get_node_id_by_key_id $alex_key_id)
        cex_nixos_node_id=$(get_node_id_by_key_id $cex_nixos_key_id)
        cex_node_id=$(get_node_id_by_key_id $cex_key_id)
        de0_node_id=$(get_node_id_by_key_id $de0_key_id)
        fakesynology_nixos_node_id=$(get_node_id_by_key_id $fakesynology_nixos_key_id)
        fakesynology_node_id=$(get_node_id_by_key_id $fakesynology_key_id)
        hel0_node_id=$(get_node_id_by_key_id $hel0_key_id)
        hilonix_node_id=$(get_node_id_by_key_id $hilonix_key_id)
        lelonix_node_id=$(get_node_id_by_key_id $lelonix_key_id)
        # keep-sorted end

        set_node_tags_by_node_id() {
          local node_id=$1
          shift

          if [[ -n $node_id ]]; then
            $headscale_cmd nodes tag --identifier $node_id --tags "$@"
          fi
        }

        # ensure tags for already-registered nodes (preauth key tags only apply at registration time)
        # keep-sorted start
        set_node_tags_by_node_id "$cex_nixos_node_id" tag:cex-nixos
        set_node_tags_by_node_id "$cex_node_id" tag:cex
        set_node_tags_by_node_id "$de0_node_id" tag:de0
        set_node_tags_by_node_id "$fakesynology_nixos_node_id" tag:fakesynology-nixos
        set_node_tags_by_node_id "$fakesynology_node_id" tag:fakesynology
        set_node_tags_by_node_id "$hel0_node_id" tag:hel0
        set_node_tags_by_node_id "$hilonix_node_id" tag:hilonix
        set_node_tags_by_node_id "$lelonix_node_id" tag:lelonix
        # keep-sorted end

        # every agentbox of de0, tagged by its name
        ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: machine: ''
            agentbox_key_id=$(reconcile_preauth_key $agentboxes_id \
              ${machine.preauthKeyPrefix} \
              ${config.sops.secrets."services/headscale/preauth-keys/agentbox-${name}/bcrypt-hash".path} \
              '["tag:agentbox-${name}"]')

            ensure_preauth_key_used $agentbox_key_id

            set_node_tags_by_node_id "$(get_node_id_by_key_id $agentbox_key_id)" tag:agentbox-${name}
          '')
          agentboxes.machines)}

        rename_node_by_node_id() {
          local node_id=$1
          local new_node_name=$2

          if [[ -n $node_id ]]; then
            $headscale_cmd nodes rename --identifier $node_id $new_node_name
          fi
        }

        rename_node_by_node_id "$alex_node_id" alex # ios sends `localhost` as hostname; rename to the desired name
      '';
    };
  };
}
