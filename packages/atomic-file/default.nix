{
  # keep-sorted start
  buildPythonPackage,
  python,
  # keep-sorted end
}:
buildPythonPackage {
  pname = "atomic-file";

  version = "0";

  src = ./.;

  format = "other";

  installPhase = ''
    install -D --mode=644 atomic_file.py $out/${python.sitePackages}/atomic_file.py
  '';

  passthru.skipUpdate = true; # the module lives in this repository

  meta.platforms = [
    # keep-sorted start
    "aarch64-linux"
    "x86_64-linux"
    # keep-sorted end
  ];
}
