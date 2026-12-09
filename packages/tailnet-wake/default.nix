{
  # keep-sorted start
  buildPythonPackage,
  python,
  # keep-sorted end
}:
buildPythonPackage {
  pname = "tailnet-wake";

  version = "0";

  src = ./.;

  format = "other";

  installPhase = ''
    install -D --mode=644 tailnet_wake.py $out/${python.sitePackages}/tailnet_wake.py
  '';

  passthru.skipUpdate = true; # the module lives in this repository

  meta.platforms = [
    # keep-sorted start
    "aarch64-linux"
    "x86_64-linux"
    # keep-sorted end
  ];
}
