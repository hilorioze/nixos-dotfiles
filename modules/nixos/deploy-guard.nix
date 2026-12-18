{lib, ...}: {
  options.system.deployGuard = lib.mkOption {
    type = with lib.types;
      nullOr (submodule {
        options = {
          checkHealth = lib.mkOption {type = package;};
          recoverServices = lib.mkOption {type = package;};
        };
      });

    default = null;
  };
}
