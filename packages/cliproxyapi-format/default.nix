{
  # keep-sorted start
  buildPythonPackage,
  python,
  # keep-sorted end
}:
buildPythonPackage {
  pname = "cliproxyapi-format";

  version = "0";

  src = ./.;

  pyproject = false;

  installPhase = ''
    install -D --mode=644 --target-directory=$out/${python.sitePackages} cliproxyapi_catalog.py cliproxyapi_format.py
  '';

  passthru.skipUpdate = true; # the module lives in this repository
}
