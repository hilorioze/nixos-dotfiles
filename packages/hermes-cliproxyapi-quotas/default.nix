{
  # keep-sorted start
  hermes-agent,
  stdenvNoCC,
  # keep-sorted end
}:
stdenvNoCC.mkDerivation {
  pname = "hermes-cliproxyapi-quotas";

  version = "0";

  src = ./cliproxyapi_quotas;

  installPhase = ''
    runHook preInstall

    install -D --mode=644 --target-directory=$out __init__.py plugin.yaml

    runHook postInstall
  '';

  passthru = {
    extraPythonPackages = [(hermes-agent.python.pkgs.callPackage ../cliproxyapi-format {})]; # hermes filters out modules built for a different python derivation

    skipUpdate = true; # the plugin lives in this repository
  };

  meta.platforms = ["aarch64-linux"];
}
