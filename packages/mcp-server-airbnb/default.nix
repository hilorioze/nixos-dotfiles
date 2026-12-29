{
  # keep-sorted start
  buildNpmPackage,
  fetchFromGitHub,
  lib,
  nix-update-script,
  # keep-sorted end
}:
buildNpmPackage (finalAttrs: {
  pname = "mcp-server-airbnb";

  version = "0.5.0";

  src = fetchFromGitHub {
    owner = "openbnb-org";
    repo = "mcp-server-airbnb";

    tag = "v${finalAttrs.version}";
    hash = "sha256-i+aC+uoOKZ6mDDt09fDfDfYVhMU4d41EQGQH8wImDYo=";
  };

  npmDepsHash = "sha256-ZjkgASeTTS7u/P14LnqNjv1LmL4L7MqwafuO6IEO9n0=";

  passthru.updateScript = nix-update-script {};

  meta = {
    description = "MCP server for searching Airbnb listings";
    homepage = "https://github.com/openbnb-org/mcp-server-airbnb";

    license = lib.licenses.mit;

    mainProgram = "mcp-server-airbnb";

    platforms = ["x86_64-linux"];
  };
})
