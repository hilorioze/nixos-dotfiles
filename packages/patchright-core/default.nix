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

  version = "1.66.1";

  src = fetchzip {
    url = "https://registry.npmjs.org/patchright-core/-/patchright-core-${finalAttrs.version}.tgz";

    hash = "sha256-RuU2AnROxSupMM6Ps2g1p4MO0BFKOL5tOZ9z4h8twMQ=";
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
