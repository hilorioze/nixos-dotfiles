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

  version = "1.66.0";

  src = fetchzip {
    url = "https://registry.npmjs.org/patchright-core/-/patchright-core-${finalAttrs.version}.tgz";

    hash = "sha256-G8LOwZxUGiWDxXWOI50Jp+n5MrrLQMcMi9N5CAHi8mM=";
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
