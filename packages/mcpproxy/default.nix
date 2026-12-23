{
  # keep-sorted start
  fetchzip,
  lib,
  nix-update-script,
  stdenvNoCC,
  # keep-sorted end
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "mcpproxy";

  version = "0.78.1";

  src = fetchzip {
    url = "https://github.com/smart-mcp-proxy/mcpproxy-go/releases/download/v${finalAttrs.version}/mcpproxy-${finalAttrs.version}-linux-arm64.tar.gz";

    hash = "sha256-EtqIp1DL9c6f8Ay9GZ+AJr4wAJHoGGtvNZNdbfhk1Q8=";

    # the archive holds only the static binary
    stripRoot = false;
  };

  installPhase = ''
    runHook preInstall

    install -D --mode=755 mcpproxy $out/bin/mcpproxy

    runHook postInstall
  '';

  passthru.updateScript.command = nix-update-script {};

  meta = {
    description = "Proxy that puts many MCP servers behind one endpoint with tool discovery and quarantine";
    homepage = "https://github.com/smart-mcp-proxy/mcpproxy-go";

    license = lib.licenses.mit;
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];

    mainProgram = "mcpproxy";

    platforms = ["aarch64-linux"];
  };
})
