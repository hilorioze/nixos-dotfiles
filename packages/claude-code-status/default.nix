{
  # keep-sorted start
  buildPythonPackage,
  cliproxyapi-format,
  python,
  # keep-sorted end
}:
buildPythonPackage {
  pname = "claude-code-status";

  version = "0";

  src = ./.;

  format = "other";

  dependencies = [cliproxyapi-format];

  installPhase = ''
    install -D --mode=644 claude_code_status.py $out/${python.sitePackages}/claude_code_status.py
  '';

  passthru.skipUpdate = true; # the module lives in this repository

  meta.platforms = [
    # keep-sorted start
    "aarch64-linux"
    "x86_64-linux"
    # keep-sorted end
  ];
}
