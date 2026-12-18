{
  # keep-sorted start
  hermes-agent,
  jq,
  stdenvNoCC,
  unstablePkgs,
  # keep-sorted end
}:
stdenvNoCC.mkDerivation {
  pname = "hermes-cliproxyapi-quotas";

  version = "0";

  src = ./cliproxyapi_quotas;

  nativeBuildInputs = [jq];

  installPhase = ''
    runHook preInstall

    install -D --mode=644 --target-directory=$out __init__.py plugin.yaml

    jq --exit-status '.models | map({key: .slug, value: .priority}) | from_entries' ${unstablePkgs.cliproxyapi.src}/internal/registry/models/codex_client_models.json >$out/codex-priorities.json

    runHook postInstall
  '';

  passthru = {
    extraPythonPackages = [(hermes-agent.python.pkgs.callPackage ../cliproxyapi-format {})]; # hermes filters out modules built for a different python derivation

    skipUpdate = true; # the plugin lives in this repository
  };

  meta.platforms = ["aarch64-linux"];
}
