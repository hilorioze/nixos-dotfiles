{
  # keep-sorted start
  config,
  lib,
  # keep-sorted end
  ...
}: {
  services.garage.settings = {
    replication_factor = 1;

    rpc_bind_addr = "127.0.0.1:3901"; # the cli connects here as well while `rpc_public_addr` is unset
  };

  systemd.services.garage.serviceConfig.ExecStart = lib.mkForce "${lib.getExe config.services.garage.package} server --single-node"; # give the node the whole layout on the first start
}
