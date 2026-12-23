{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: let
  # host -> the public half of its node key: openssl pkey -in <key> -pubout -outform DER | tail --bytes=32 | xxd -plain -cols 0
  nodeIds = {
    # keep-sorted start
    cex-nixos = "83cd46b931ed1df47416201a9e05c249eb0f193a8c1984600bc33e9b8f5c50b5";
    de0 = "a5b459d42510c06b5778f35b9a45ca873dbf2d3d0b100bbb2f887f190ab73e8e";
    se0 = "3f02d25d7406fec9bad4f01e5790cf8323b0553ab72fc6513cd847bae6f7ed9e";
    # keep-sorted end
  };
in {
  # , openssl genpkey -algorithm ed25519
  sops.secrets."services/garage/node-key".restartUnits = ["garage.service"];

  services = {
    garage.settings = {
      replication_factor = 3; # reads and writes go on without one of the nodes; with 2 copies only reads would

      rpc_bind_addr = "[::]:3901";
      rpc_public_addr_subnet = "100.64.0.0/10"; # announce the tailnet address; the host's own name resolves to loopback

      bootstrap_peers = lib.mapAttrsToList (hostName: id: "${id}@${hostName}.${config.networking.domain}:3901") nodeIds;
    };

    restic.snapshot.exclude = ["/var/lib/private/${config.systemd.services.garage.serviceConfig.StateDirectory}"]; # the other nodes hold the same data
  };

  systemd.services = {
    garage = {
      # garage looks its tailnet address up only at start
      after = ["tailscale-online.target"];
      wants = ["tailscale-online.target"];

      path = [pkgs.openssl];

      serviceConfig.LoadCredential = ["node-key:${config.sops.secrets."services/garage/node-key".path}"];

      # garage keeps the key as raw bytes, the private half and then the public one
      preStart = let
        inherit (config.services.garage.settings) metadata_dir;
      in ''
        umask 077

        mkdir --parents ${metadata_dir}

        openssl pkey -in $CREDENTIALS_DIRECTORY/node-key -pubout -outform DER | tail --bytes=32 >${metadata_dir}/node_key.pub
        openssl pkey -in $CREDENTIALS_DIRECTORY/node-key -outform DER | tail --bytes=32 | cat - ${metadata_dir}/node_key.pub >${metadata_dir}/node_key
      '';
    };

    # assigns every node its share of the data
    garage-layout = {
      requiredBy = ["garage-setup.service"];

      after = ["garage.service"];
      requires = ["garage.service"];

      before = ["garage-setup.service"];

      path = [
        # keep-sorted start
        config.services.garage.package
        pkgs.jq
        # keep-sorted end
      ];

      serviceConfig = {
        Type = "oneshot";

        RemainAfterExit = "yes";

        EnvironmentFile = config.services.garage.environmentFile;
      };

      script = let
        roles = pkgs.writeText "garage-roles.json" (builtins.toJSON (lib.mapAttrsToList (hostName: id: {
            inherit id;

            zone = hostName;

            capacity = 100 * 1000 * 1000 * 1000;

            tags = [];
          })
          nodeIds));
      in ''
        until garage status >/dev/null 2>&1; do
          sleep 1
        done

        until garage json-api GetClusterLayout | jq --exit-status --slurpfile roles ${roles} '(.roles | map({id, zone, capacity, tags}) | sort_by(.id)) == ($roles[0] | sort_by(.id))' >/dev/null; do
          # a reinstalled node first gets the current layout from the others
          if garage json-api GetClusterStatus | jq --exit-status --slurpfile roles ${roles} '($roles[0] | map(.id)) - (.nodes | map(select(.isUp).id)) == []' >/dev/null; then
            layout=$(garage json-api GetClusterLayout)

            jq --slurpfile roles ${roles} '{roles: ($roles[0] + ((.roles | map(.id)) - ($roles[0] | map(.id)) | map({id: ., remove: true})))}' <<<$layout | garage json-api UpdateClusterLayout - >/dev/null
            jq '{version: (.version + 1)}' <<<$layout | garage json-api ApplyClusterLayout -
          fi

          sleep 1
        done
      '';
    };
  };
}
