{lib, ...}: {
  options.virtualisation.agentbox = with lib.types; {
    domain = lib.mkOption {
      type = str;
    };

    bridge = {
      address = lib.mkOption {
        type = str;
      };

      prefixLength = lib.mkOption {
        type = ints.between 0 32;
      };
    };

    mcpProxy.port = lib.mkOption {
      type = port;
    };

    machines = lib.mkOption {
      type = attrsOf (submodule {
        options = {
          address = lib.mkOption {
            type = str;
          };

          preauthKeyPrefix = lib.mkOption {
            type = str;
          };

          sshHostKey = lib.mkOption {
            type = str;
          };

          flake = lib.mkOption {
            type = str;
          };
        };
      });

      default = {};
    };
  };
}
