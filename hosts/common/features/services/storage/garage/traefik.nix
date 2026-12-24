# the public names of the cluster; `tofu/cloudflare/garage.tofu` points them at the hosts that import this
{
  # keep-sorted start
  config,
  lib,
  # keep-sorted end
  ...
}: {
  services = {
    garage.settings.s3_web = {
      bind_addr = "127.0.0.1:3902";

      root_domain = ".${config.networking.domain}"; # the rest of the host name is the bucket's
    };

    traefik.dynamicConfigOptions.http = {
      routers = lib.mkMerge [
        {
          garage-s3 = {
            entryPoints = ["https"];
            rule = "Host(`s3.${config.networking.domain}`)";

            service = "garage-s3";
          };
        }

        # buckets anyone can read
        (lib.genAttrs [
            # keep-sorted start
            "hisonix"
            "nix-cache"
            # keep-sorted end
          ] (bucket: {
            entryPoints = ["https"];
            rule = "Host(`${bucket}.${config.networking.domain}`)";

            service = "garage-web";
          }))
      ];

      services = {
        # keep-sorted start
        garage-s3.loadBalancer.servers = [{url = "http://${config.services.garage.settings.s3_api.api_bind_addr}";}];
        garage-web.loadBalancer.servers = [{url = "http://${config.services.garage.settings.s3_web.bind_addr}";}];
        # keep-sorted end
      };
    };
  };
}
