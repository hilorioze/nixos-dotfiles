# serves the `nix-cache` bucket at the name shared by the hosts in `tofu/cloudflare/nix-cache.tofu`
{config, ...}: {
  services = {
    garage.settings.s3_web = {
      bind_addr = "127.0.0.1:3902";

      root_domain = ".${config.networking.domain}"; # the rest of the host name is the bucket's
    };

    traefik.dynamicConfigOptions.http = {
      routers.nix-cache = {
        entryPoints = ["https"];
        rule = "Host(`nix-cache.${config.networking.domain}`)";

        service = "nix-cache";
      };

      services.nix-cache.loadBalancer.servers = [{url = "http://${config.services.garage.settings.s3_web.bind_addr}";}];
    };
  };
}
