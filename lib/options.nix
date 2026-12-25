{lib}: {
  listOfSubmodule = options:
    with lib.types;
      listOf (submodule {inherit options;});

  nullable = type:
    lib.mkOption {
      type = lib.types.nullOr type;

      default = null;
    };
}
