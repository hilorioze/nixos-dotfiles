{
  # keep-sorted start
  buildNpmPackage,
  fetchFromGitHub,
  lib,
  nix-update-script,
  # keep-sorted end
}:
buildNpmPackage (finalAttrs: {
  pname = "dynamic-telegram-bot-api-mcp";

  version = "10.5.0";

  src = fetchFromGitHub {
    owner = "PrimeUpYourLife";
    repo = "dynamic-telegram-bot-api-mcp";

    tag = "v${finalAttrs.version}";
    hash = "sha256-Cz8vlB25PeDI1KBYcB19ciO90rXdW01CsGZJ/7RalvQ=";
  };

  npmDepsHash = "sha256-WDeym2ChjrGo60VUL5Fsjx8mkoFbh1wzrIWZVHnZliU=";

  passthru.updateScript = nix-update-script {};

  meta = {
    description = "MCP server for the complete Telegram Bot API";
    homepage = "https://github.com/PrimeUpYourLife/dynamic-telegram-bot-api-mcp";

    license = lib.licenses.mit;

    mainProgram = "telegram-bot-api-mcp";

    platforms = ["aarch64-linux"];
  };
})
