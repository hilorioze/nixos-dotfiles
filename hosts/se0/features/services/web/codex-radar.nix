{config, ...}: {
  sops.secrets."credentials/ghcr/hilorioze/pull/token" = {};

  virtualisation.oci-containers.containers.codex-radar = {
    image = "ghcr.io/hilorioze/codex-radar:main@sha256:53282ad7153dc3138bea0eb78777d55fb69726a550fc7b076fd686080daf2094";

    login = {
      registry = "ghcr.io";

      username = "hilorioze";
      passwordFile = config.sops.secrets."credentials/ghcr/hilorioze/pull/token".path;
    };

    labels = {
      "traefik.enable" = "true";

      "traefik.http.routers.codex-radar-http.entryPoints" = "http";
      "traefik.http.routers.codex-radar-http.rule" = "Host(`codex-radar.${config.networking.domain}`)";
      "traefik.http.routers.codex-radar-http.middlewares" = "redirect-to-https@file";
      "traefik.http.routers.codex-radar-http.service" = "noop@internal";

      "traefik.http.routers.codex-radar.entryPoints" = "https";
      "traefik.http.routers.codex-radar.rule" = "Host(`codex-radar.${config.networking.domain}`)";
      "traefik.http.routers.codex-radar.service" = "codex-radar";

      "traefik.http.services.codex-radar.loadBalancer.server.port" = "8080";
    };

    volumes = ["codex-radar-data:/data"];
  };
}
