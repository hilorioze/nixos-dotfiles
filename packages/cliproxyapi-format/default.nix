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

  format = "other";

  installPhase = ''
    install -D --mode=644 cliproxyapi_format.py $out/${python.sitePackages}/cliproxyapi_format.py
  '';

  passthru.skipUpdate = true; # the module lives in this repository
}
