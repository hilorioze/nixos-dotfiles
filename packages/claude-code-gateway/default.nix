{
  # keep-sorted start
  atomic-file,
  claude-code-status,
  cliproxyapi-accounts,
  cliproxyapi-format,
  codex,
  python3Packages,
  runCommand,
  writers,
  # keep-sorted end
}: let
  # the prompt codex reviews its agent's actions with; only these files of its source stay in the closure
  guardianTemplates = runCommand "codex-guardian-templates" {} ''
    cp --recursive ${codex.src}/codex-rs/prompts/templates/guardian $out
  '';
in
  (writers.writePython3Bin "claude-code-gateway" {
    libraries = [
      # keep-sorted start
      atomic-file
      claude-code-status
      cliproxyapi-accounts
      cliproxyapi-format
      python3Packages.aiohttp
      # keep-sorted end
    ];

    makeWrapperArgs = ["--set CODEX_GUARDIAN_TEMPLATES ${guardianTemplates}"];

    doCheck = false; # treefmt already lints the script with ruff
  } (builtins.readFile ./claude-code-gateway.py)).overrideAttrs (oldAttrs: {
    passthru.skipUpdate = true; # the script lives in this repository

    meta =
      oldAttrs.meta
      // {
        platforms = ["aarch64-linux"];
      };
  })
