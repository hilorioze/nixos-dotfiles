# serves the `nix-cache` bucket to the cloudflare worker in `tofu/cloudflare/nix-cache.js`
{config, ...}: {
  services = {
    garage.settings.s3_web = {
      bind_addr = "127.0.0.1:3902";

      root_domain = ".${config.networking.fqdn}"; # the rest of the host name is the bucket's
    };

    traefik.dynamicConfigOptions.http = {
      routers.nix-cache = {
        entryPoints = ["https"];
        rule = "Host(`nix-cache.${config.networking.fqdn}`)";

        service = "nix-cache";
      };

      services.nix-cache.loadBalancer.servers = [{url = "http://${config.services.garage.settings.s3_web.bind_addr}";}];
    };
  };
}
