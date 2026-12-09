{lib, ...}: {
  options.networking.sleepProxy = {
    # the proxies take a sleeping host's tailnet node one at a time, in this order; hosts without one are no proxies
    priority = lib.mkOption {
      type = with lib.types; nullOr ints.unsigned;

      default = null;
    };

    # a proxy in the sleeping hosts' lan also answers arp and mdns for them and wakes them by their lan addresses
    lan = lib.mkOption {
      type = lib.types.bool;

      default = false;
    };
  };
}
