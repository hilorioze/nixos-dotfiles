{lib, ...}: {
  # the devices headscale admits to the tailnet, each through a preauth key of its own
  options.networking.tailnet.devices = lib.mkOption {
    type = with lib.types;
      attrsOf (submodule ({config, ...}: {
        options = {
          # the headscale user owning the key; the acl trusts a tagged device by its tag and the user's role, an untagged one by the user's group
          user = lib.mkOption {
            type = enum [
              # keep-sorted start
              "danil"
              "deployer"
              "guests"
              "home"
              "servers"
              # keep-sorted end
            ];
          };

          preauthKeyPrefix = lib.mkOption {
            type = str;
          };

          # the device's nodes carry a tag named after it
          tagged = lib.mkOption {
            type = bool;

            default = false;
          };

          # any number of nodes register through the key
          shared = lib.mkOption {
            type = bool;

            default = false;
          };

          # each node goes away 2 min after going offline
          ephemeral = lib.mkOption {
            type = bool;

            default = config.shared;
          };

          # tailnet clients resolve the device's name in the public domain to its tailnet addresses
          published = lib.mkOption {
            type = bool;

            default = config.tagged && !config.shared;
          };
        };
      }));

    default = {};
  };
}
