{stdenvNoCC}:
stdenvNoCC.mkDerivation {
  pname = "hermes-open-topic";

  version = "0";

  src = ./open_topic;

  installPhase = ''
    runHook preInstall

    install -D --mode=644 --target-directory=$out __init__.py plugin.yaml

    runHook postInstall
  '';

  passthru.skipUpdate = true; # the plugin lives in this repository

  meta.platforms = ["aarch64-linux"];
}
