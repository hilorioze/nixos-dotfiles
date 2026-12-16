{
  # keep-sorted start
  atomic-file,
  buildPythonPackage,
  python,
  # keep-sorted end
}:
buildPythonPackage {
  pname = "claude-code-rate-limits";

  version = "0";

  src = ./.;

  format = "other";

  dependencies = [atomic-file];

  installPhase = ''
    install -D --mode=644 claude_code_rate_limits.py $out/${python.sitePackages}/claude_code_rate_limits.py
  '';

  passthru.skipUpdate = true; # the module lives in this repository

  meta.platforms = ["x86_64-linux"];
}
