{
  # keep-sorted start
  autoPatchelfHook,
  copyDesktopItems,
  dbus,
  fetchurl,
  lib,
  libgcc,
  libglvnd,
  libxcb,
  libxkbcommon,
  makeDesktopItem,
  makeWrapper,
  stdenvNoCC,
  steam,
  vulkan-loader,
  wayland,
  # keep-sorted end
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "vicelauncher";

  version = "3.0.9";

  src = fetchurl {
    url = "https://github.com/LuckyHead11/ViceLauncher/releases/download/v${finalAttrs.version}/ViceLauncher-${finalAttrs.version}-linux-x86_64.tar.gz";

    hash = "sha256-x0snyTU/8y3KwvDI7VHnkpKFJg+YJyMaa3sdS+RnNn4=";
  };

  strictDeps = true;

  nativeBuildInputs = [
    # keep-sorted start
    autoPatchelfHook
    copyDesktopItems
    makeWrapper
    # keep-sorted end
  ];

  buildInputs = [
    # keep-sorted start
    dbus
    libgcc
    libxcb
    libxkbcommon
    # keep-sorted end
  ];

  # loaded with `dlopen`
  runtimeDependencies = [
    # keep-sorted start
    libglvnd
    vulkan-loader
    wayland
    # keep-sorted end
  ];

  desktopItems = [
    (makeDesktopItem {
      name = "io.github.luckyhead11.ViceLauncher";

      desktopName = "ViceLauncher";
      icon = "io.github.luckyhead11.ViceLauncher";

      exec = finalAttrs.meta.mainProgram;

      startupNotify = true;
      startupWMClass = "io.github.luckyhead11.ViceLauncher";

      categories = ["Game"];
    })
  ];

  installPhase = let
    # the launcher starts proton itself, so it needs the environment steam gives to games
    steamRun =
      (steam.override {
        extraPkgs = pkgs:
          with pkgs; [
            # keep-sorted start
            cabextract # unpacks microsoft's shader compiler; ray tracing breaks with the one from wine
            git
            # keep-sorted end
          ];
      }).run-free;
  in ''
    runHook preInstall

    mkdir --parents $out/share/vicelauncher

    cp --recursive Data Recipes VERSION game-builds.json logo.png logo-christmas.png runners.json vicelauncher $out/share/vicelauncher/

    install -D --mode=644 logo.png $out/share/icons/hicolor/256x256/apps/io.github.luckyhead11.ViceLauncher.png

    makeWrapper ${lib.getExe steamRun} $out/bin/${finalAttrs.meta.mainProgram} \
      --add-flags $out/share/vicelauncher/vicelauncher

    runHook postInstall
  '';

  meta = {
    description = "Launcher for community PC ports of GTA games";
    homepage = "https://github.com/LuckyHead11/ViceLauncher";

    license = lib.licenses.asl20;
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];

    mainProgram = "vicelauncher";

    platforms = ["x86_64-linux"];
  };
})
