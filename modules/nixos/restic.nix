{lib, ...}: {
  # what the backups of a host take from its snapshot, as paths of the running host
  options.services.restic.snapshot = {
    paths = lib.mkOption {
      type = with lib.types; listOf str;

      default = ["/"];
    };

    exclude = lib.mkOption {
      type = with lib.types; listOf str;

      default = [];
    };
  };
}
