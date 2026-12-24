{
  # keep-sorted start
  config,
  lib',
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  sops.secrets."credentials/cloudflare/zones/hilorioze.com/api-token".restartUnits = ["cloudflare-ddns-home.service"];

  # point `home` at the public address of the network the host is in
  systemd.services.cloudflare-ddns-home = lib.mkMerge [
    lib'.systemd.hardening

    {
      wantedBy = ["multi-user.target"];

      after = ["network-online.target"];
      wants = ["network-online.target"];

      environment = {
        DOMAINS = "home.${config.networking.domain}";

        IP6_PROVIDER = "none"; # ipv6 has no nat; the record would point at this host alone

        CLOUDFLARE_API_TOKEN_FILE = "%d/api-token"; # systemd turns `%d` into the folder with the unit's credentials
      };

      serviceConfig = {
        DynamicUser = true;

        LoadCredential = "api-token:${config.sops.secrets."credentials/cloudflare/zones/hilorioze.com/api-token".path}";

        ExecStart = lib.getExe pkgs.cloudflare-ddns;

        Restart = "on-failure";
        RestartSec = 30;
      };
    }
  ];
}
