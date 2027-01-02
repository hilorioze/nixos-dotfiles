{config, ...}: {
  sops.secrets."credentials/ghcr/hilorioze/pull/token" = {};

  virtualisation.oci-containers.containers.carcass = {
    image = "ghcr.io/hilorioze/carcass:main@sha256:32590d7ab20a87134554d5d6197ecd3942c7985a032b6044b00e3b608673f61b";

    login = {
      registry = "ghcr.io";

      username = "hilorioze";
      passwordFile = config.sops.secrets."credentials/ghcr/hilorioze/pull/token".path;
    };

    labels = {
      "traefik.enable" = "true";

      "traefik.http.routers.carcass-http.entryPoints" = "http";
      "traefik.http.routers.carcass-http.rule" = "Host(`carcass.${config.networking.domain}`)";
      "traefik.http.routers.carcass-http.middlewares" = "redirect-to-https@file";
      "traefik.http.routers.carcass-http.service" = "noop@internal";

      "traefik.http.routers.carcass.entryPoints" = "https";
      "traefik.http.routers.carcass.rule" = "Host(`carcass.${config.networking.domain}`)";
      "traefik.http.routers.carcass.middlewares" = "oidc-login@file";
      "traefik.http.routers.carcass.service" = "carcass";

      "traefik.http.services.carcass.loadBalancer.server.port" = "4180";
    };

    volumes = ["carcass-data:/data"];

    extraOptions = ["--init"]; # forward stop signals to node
  };
}
