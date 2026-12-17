{
  # keep-sorted start
  fetchFromGitHub,
  ghidra,
  lib,
  # keep-sorted end
}:
ghidra.buildGhidraExtension (finalAttrs: {
  pname = "ghidra-mcp-plugin";

  version = "7.2.0";

  src = fetchFromGitHub {
    owner = "bethington";
    repo = "ghidra-mcp";

    tag = "v${finalAttrs.version}";
    hash = "sha256-1hhJi8t5QJoI3SwMTdWoxKfnobthrMdrGBx8+Fwflus=";
  };

  # `build.gradle` writes the extension zip to `build/distributions/` instead of `dist/`
  # unpack it into ghidra's extension layout and add `.dbDirLock` so ghidra won't create lock files in the nix store
  installPhase = ''
    runHook preInstall

    extension_dir=$out/lib/ghidra/Ghidra/Extensions/GhidraMCP

    mkdir --parents $extension_dir
    unzip -d $out/lib/ghidra/Ghidra/Extensions build/distributions/GhidraMCP-${finalAttrs.version}.zip
    touch $extension_dir/.dbDirLock

    runHook postInstall
  '';

  meta = {
    description = "Ghidra plugin exposing program data over an embedded HTTP server";
    homepage = "https://github.com/bethington/ghidra-mcp";

    license = lib.licenses.asl20;

    platforms = ["x86_64-linux"];
  };
})
