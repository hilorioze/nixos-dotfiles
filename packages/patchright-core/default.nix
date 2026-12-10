{
  # keep-sorted start
  fetchzip,
  lib,
  nix-update-script,
  stdenvNoCC,
  # keep-sorted end
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "patchright-core";

  version = "1.64.3";

  src = fetchzip {
    url = "https://registry.npmjs.org/patchright-core/-/patchright-core-${finalAttrs.version}.tgz";

    hash = "sha256-KF7TDJ4RuX/yfUAvK8ZYf2Wsd8tlq4V1MUquN5Q5wV8=";
  };

  installPhase = ''
    runHook preInstall

    cp --recursive . $out

    runHook postInstall
  '';

  passthru.updateScript.command = nix-update-script {};

  meta = {
    description = "Undetected version of the Playwright testing and automation library";
    homepage = "https://github.com/Kaliiiiiiiiii-Vinyzu/patchright";

    license = lib.licenses.asl20;
  };
})
