{lib, ...}: {
  options.networking.wakeOnDemand = {
    # lets the sleep proxies match the connections that wake a host
    triggers = lib.mkOption {
      type = with lib.types; listOf str;

      default = [];
    };

    # a host going to sleep or shutting down sends the sleep proxies its tailnet state through it, and the proxy that takes its node tells the others
    sleepAnnouncementPort = lib.mkOption {
      type = lib.types.port;

      readOnly = true;

      default = 49400;
    };
  };
}
