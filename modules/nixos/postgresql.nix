{lib, ...}: {
  options.services.postgresql.authRules = lib.mkOption {
    type = with lib.types; listOf str;

    default = [];
  };
}
