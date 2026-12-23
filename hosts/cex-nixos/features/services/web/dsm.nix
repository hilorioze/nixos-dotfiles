{
  # keep-sorted start
  config,
  lib,
  # keep-sorted end
  ...
}: {
  networking.upnp.portMappings = [
    # keep-sorted start numeric=yes
    "80/TCP"
    "443/TCP"
    "443/UDP" # http/3
    # keep-sorted end
  ];

  services.traefik = {
    staticConfigOptions.entryPoints.https.transport.respondingTimeouts.readTimeout = 0; # the default cuts off uploads longer than 60s

    dynamicConfigOptions.http = lib.mkMerge (map (hostName: let
        publicHost = "${hostName}.${config.networking.domain}";
      in {
        routers = {
          # dsm renews its own certificate over http
          "${hostName}-acme" = {
            entryPoints = ["http"];
            rule = "Host(`${publicHost}`) && PathPrefix(`/.well-known/acme-challenge/`)";

            service = "${hostName}-acme";
          };

          "${hostName}-http" = {
            entryPoints = ["http"];
            rule = "Host(`${publicHost}`)";

            middlewares = ["redirect-to-https"];

            service = "noop@internal";
          };

          ${hostName} = {
            entryPoints = ["https"];
            rule = "Host(`${publicHost}`)";

            service = hostName;
          };
        };

        # reach the nas over the lan; its public name leads to the tailnet address, where dsm loses the visitor's address
        services = {
          "${hostName}-acme".loadBalancer.servers = [{url = "http://${hostName}.local";}];

          ${hostName}.loadBalancer = {
            servers = [{url = "https://${hostName}.local:5001";}];

            serversTransport = hostName;
          };
        };

        serversTransports.${hostName}.serverName = publicHost; # dsm's certificate has only the public name
      }) [
        # keep-sorted start
        "cex"
        "fakesynology"
        # keep-sorted end
      ]);
  };
}
