{
  # keep-sorted start
  config,
  lib,
  # keep-sorted end
  ...
}: {
  services.traefik = {
    staticConfigOptions.entryPoints.https.transport.respondingTimeouts.readTimeout = lib.mkForce 0; # uploads to the nas can take hours; telegram-bot-api sets a shorter limit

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

        services = {
          "${hostName}-acme".loadBalancer.servers = [{url = "http://${publicHost}";}]; # the tailnet resolves the name to the nas itself

          ${hostName}.loadBalancer.servers = [{url = "https://${publicHost}:5001";}];
        };
      }) [
        # keep-sorted start
        "cex"
        "fakesynology"
        # keep-sorted end
      ]);
  };
}
