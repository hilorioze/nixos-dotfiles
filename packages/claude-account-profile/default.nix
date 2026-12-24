{
  # keep-sorted start
  buildPythonPackage,
  python,
  # keep-sorted end
}:
buildPythonPackage {
  pname = "claude-account-profile";

  version = "0";

  src = ./.;

  format = "other";

  installPhase = ''
    install -D --mode=644 claude_account_profile.py $out/${python.sitePackages}/claude_account_profile.py
  '';

  passthru.skipUpdate = true; # the module lives in this repository

  meta.platforms = ["x86_64-linux"];
}
