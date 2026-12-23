{
  # keep-sorted start
  config,
  pkgs,
  # keep-sorted end
  ...
}: {
  sops = {
    # , openssl rand -hex 32
    secrets."services/garage/rpc-secret" = {};

    templates."services/garage.env" = {
      content = "GARAGE_RPC_SECRET=${config.sops.placeholder."services/garage/rpc-secret"}";

      restartUnits = ["garage.service"];
    };
  };

  services.garage = {
    enable = true;

    package = pkgs.garage_2;

    environmentFile = config.sops.templates."services/garage.env".path;

    settings = {
      db_engine = "sqlite"; # lmdb can get corrupted by an unclean shutdown

      s3_api = {
        api_bind_addr = "127.0.0.1:3900";

        s3_region = "garage";
      };
    };
  };

  # clients append their buckets and keys to the script and require the unit
  systemd.services.garage-setup = {
    after = ["garage.service"];
    requires = ["garage.service"];

    path = [config.services.garage.package];

    serviceConfig = {
      Type = "oneshot";

      RemainAfterExit = "yes";

      EnvironmentFile = config.services.garage.environmentFile;
    };

    # unlike `garage status`, the bucket list answers only once enough nodes are connected
    script = ''
      until garage bucket list >/dev/null 2>&1; do
        sleep 1
      done
    '';
  };
}
