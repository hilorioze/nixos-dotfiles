{
  # keep-sorted start
  SDL2,
  bzip2,
  ensureNewerSourcesForZipFilesHook,
  fetchFromGitHub,
  freetype,
  lib,
  libogg,
  libopus,
  libvorbis,
  libx11,
  makeWrapper,
  nix-update-script,
  opusfile,
  pkg-config,
  python3,
  stdenv,
  wafHook,
  # keep-sorted end
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "xash3d-fwgs";

  version = "0-unstable-2026-12-26";

  src = fetchFromGitHub {
    owner = "FWGS";
    repo = "xash3d-fwgs";

    rev = "2ff75a9b7d9e5afc5c7f9593fc3ca6f89c6d4df4";
    hash = "sha256-hHzWeLE7R1BtmXH/he6iVkJh8wzk2uBbLTHY82deYls=";

    fetchSubmodules = true;
  };

  # without `.git` waf bakes `None` as the commit date, the engine then reports build number `-1` and mods refuse to start
  postPatch = ''
    substituteInPlace public/wscript \
      --replace-fail "conf.get_git_commit_date()" "'${lib.removePrefix "0-unstable-" finalAttrs.version}'"
  '';

  strictDeps = true;

  nativeBuildInputs = [
    # keep-sorted start
    ensureNewerSourcesForZipFilesHook
    makeWrapper
    pkg-config
    python3
    wafHook
    # keep-sorted end
  ];

  buildInputs = [
    # keep-sorted start
    SDL2
    bzip2
    freetype
    libogg
    libopus
    libvorbis
    libx11
    opusfile
    # keep-sorted end
  ];

  dontAddPrefix = true;

  wafConfigureFlags = ["--64bits"];

  wafInstallFlags = ["--destdir=${placeholder "out"}/lib"];

  postInstall = ''
    makeWrapper $out/lib/xash3d $out/bin/${finalAttrs.meta.mainProgram} \
      --set XASH3D_RODIR $out/lib/valve \
      --run 'export XASH3D_BASEDIR=$HOME/.xash3d/'
  '';

  # upstream only moves `continuous*` prerelease tags; follow `master` and keep them out of the version
  passthru.updateScript.command = nix-update-script {
    extraArgs = ["--version=branch" "--version-regex=^(0-unstable-.+)$"];
  };

  meta = {
    description = "GoldSrc-compatible game engine";
    homepage = "https://github.com/FWGS/xash3d-fwgs";

    license = lib.licenses.gpl3Plus;

    mainProgram = "xash3d";

    platforms = ["x86_64-linux"];
  };
})
