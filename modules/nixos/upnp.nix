{lib, ...}: {
  # ports a host publishes on the home router, as `<port>/<protocol>`
  options.networking.upnp.portMappings = lib.mkOption {
    type = with lib.types; listOf str;

    default = [];
  };
}
