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

  version = "0.4.0";

  src = fetchFromGitHub {
    owner = "openbnb-org";
    repo = "mcp-server-airbnb";

    tag = "v${finalAttrs.version}";
    hash = "sha256-5O3Sd09P9kT120BlCrFV0MdSeBwvIO97hvBXO+bOLdc=";
  };

  npmDepsHash = "sha256-VRhZvnI1TAbjCN0bXtL1dVUqWWRfuqrE/Pf+zq80tuI=";

  # outside the US `www.airbnb.com` answers with a javascript redirect to the country domain, which the scraper can't follow and reports as a changed page structure
  postPatch = ''
    substituteInPlace index.ts --replace-fail '"https://www.airbnb.com"' '"https://www.airbnb.ie"'
  '';

  passthru.updateScript = nix-update-script {};

  meta = {
    description = "MCP server for searching Airbnb listings";
    homepage = "https://github.com/openbnb-org/mcp-server-airbnb";

    license = lib.licenses.mit;

    mainProgram = "mcp-server-airbnb";

    platforms = ["x86_64-linux"];
  };
})
