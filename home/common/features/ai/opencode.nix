{osConfig, ...}: {
  programs.opencode = {
    enable = true;

    settings = {
      model = "llama-cpp/${osConfig.services.llama-cpp.modelId}";

      provider.llama-cpp = {
        npm = "@ai-sdk/openai-compatible";

        name = "llama.cpp";

        options.baseURL = "http://${builtins.head osConfig.systemd.sockets.llama-cpp-proxy.listenStreams}/v1";

        # opencode compacts the session before it outgrows the server's context
        models.${osConfig.services.llama-cpp.modelId}.limit = {
          context = osConfig.services.llama-cpp.settings.ctx-size;
          output = 16384;
        };
      };
    };
  };
}
