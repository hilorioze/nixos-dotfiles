{config, ...}: {
  sops.secrets."credentials/ghcr/hilorioze/pull/token" = {};

  virtualisation.oci-containers.containers.codex-radar = {
    image = "ghcr.io/hilorioze/codex-radar:main@sha256:54ccf4d261c0f00d02cbd0c59c0eb6af5dcf23be26180f4a4e263b5d6362d776";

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
