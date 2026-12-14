{
  # keep-sorted start
  cliproxyapi-format,
  python3,
  stdenvNoCC,
  # keep-sorted end
}:
stdenvNoCC.mkDerivation {
  pname = "hermes-cliproxyapi-quotas";

  version = "0";

  src = ./cliproxyapi_quotas;

  installPhase = ''
    runHook preInstall

    install -D --mode=644 --target-directory=$out __init__.py plugin.yaml ${cliproxyapi-format}/${python3.sitePackages}/cliproxyapi_format.py

    runHook postInstall
  '';

  passthru.skipUpdate = true; # the plugin lives in this repository

  meta.platforms = ["aarch64-linux"];
}
