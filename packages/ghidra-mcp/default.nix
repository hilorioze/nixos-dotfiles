{
  # keep-sorted start
  buildPythonPackage,
  fetchurl,
  lib,
  mcp,
  mcp-types,
  nix-update-script,
  pydantic,
  # keep-sorted end
}:
buildPythonPackage (finalAttrs: {
  pname = "ghidra-mcp";

  version = "7.2.0";

  src = fetchurl {
    url = "https://github.com/bethington/ghidra-mcp/releases/download/v${finalAttrs.version}/ghidra_mcp_bridge-${finalAttrs.version}-py3-none-any.whl";

    hash = "sha256-9GPruoe3JKJTadkWFjEpHE9h5u0HeVU1rAVVI8+7xKw=";
  };

  format = "wheel";

  dependencies = [
    # keep-sorted start
    mcp
    mcp-types
    pydantic
    # keep-sorted end
  ];

  # upstream tags versions it never publishes as a release, such as `v7.1.0`, so a tag can have no wheel; follow published releases
  passthru.updateScript.command = nix-update-script {
    extraArgs = ["--use-github-releases"];
  };

  meta = {
    description = "MCP bridge exposing Ghidra reverse engineering tools to AI clients";
    homepage = "https://github.com/bethington/ghidra-mcp";

    license = lib.licenses.asl20;

    mainProgram = "bridge-mcp-ghidra";

    platforms = ["x86_64-linux"];
  };
})
