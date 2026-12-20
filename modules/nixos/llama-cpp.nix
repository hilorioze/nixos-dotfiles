{lib, ...}: {
  options.services.llama-cpp.modelId = lib.mkOption {
    type = lib.types.str;
  };
}
