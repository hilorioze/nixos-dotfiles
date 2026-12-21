{config, ...}: let
  interfaceName = "amneziawg";
in {
  sops.secrets = {
    "services/amneziawg/private-key".restartUnits = ["wireguard-${interfaceName}.service"]; # the peer units restart with it through their `requires`

    "services/amneziawg/users/danil/preshared-key".restartUnits = ["wireguard-${interfaceName}-peer-danil.service"];
  };

  networking = {
    firewall.allowedUDPPorts = [config.networking.wireguard.interfaces.${interfaceName}.listenPort];

    upnp.portMappings = ["${toString config.networking.wireguard.interfaces.${interfaceName}.listenPort}/UDP"];

    nat = {
      enable = true;

      internalInterfaces = [interfaceName];
    };

    # keep peers off the host itself, the lan and the tailnet; only the internet stays reachable
    # only drops: a drop is final for the packet, while an accept would end just this chain and leave the verdict to the host's other tables
    nftables.tables.amneziawg = {
      family = "inet";

      content = ''
        chain input {
          type filter hook input priority filter; policy accept;

          iifname "${interfaceName}" drop
        }

        chain forward {
          type filter hook forward priority filter; policy accept;

          iifname "${interfaceName}" ip daddr { 10.0.0.0/8, 100.64.0.0/10, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16 } drop
        }
      '';
    };

    # obfuscated wireguard for peers whose dpi blocks plain wireguard; they go out to the internet through home
    wireguard.interfaces.${interfaceName} = {
      type = "amneziawg";

      ips = ["10.235.0.1/24"];
      mtu = 1280; # fits every path; the routes from peers behind dpi are unknown

      listenPort = 37314;

      privateKeyFile = config.sops.secrets."services/amneziawg/private-key".path;

      # peers have to match the `S` and `H` values
      extraOptions = {
        Jc = 11;
        Jmin = 35;
        Jmax = 673;

        S1 = 40;
        S2 = 135;
        S3 = 20;
        S4 = 9;

        H1 = 1846634476;
        H2 = 1127941322;
        H3 = 2052771600;
        H4 = 2023481528;
      };

      peers = [
        {
          name = "danil";

          publicKey = "3FEXmU79PVfgTgd7NtqFEGi8PuX7eB3YyTrhzIppbXU=";
          presharedKeyFile = config.sops.secrets."services/amneziawg/users/danil/preshared-key".path; # mixes a symmetric key into the handshake against a future quantum break of curve25519

          allowedIPs = ["10.235.0.2/32"];
        }
      ];
    };
  };
}
