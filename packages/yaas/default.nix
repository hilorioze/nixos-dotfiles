{
  # keep-sorted start
  android-tools,
  copyDesktopItems,
  fetchFromGitHub,
  flutter347,
  lib,
  libgit2,
  makeDesktopItem,
  mpv-unwrapped,
  nix-update-script,
  p7zip,
  pkg-config,
  rinf_cli,
  rustPlatform,
  stdenvNoCC,
  writeText,
  zlib,
  zstd,
  # keep-sorted end
}: let
  pname = "yaas";

  version = "0-unstable-2026-11-18";

  src = fetchFromGitHub {
    owner = "skrimix";
    repo = "yaas";

    rev = "1cb671ae3d55d17b8d17cde63e682eb94281c11d";
    hash = "sha256-fhJLq3rqJQi0DUy1eMwJEANUw1QKnNY/yB2vmGa0bso=";
  };

  rustDep = rustPlatform.buildRustPackage {
    inherit pname;

    inherit version;

    inherit src;

    buildAndTestSubdir = "native/hub";

    cargoHash = "sha256-tL6nxE0pJOu0lLhhOhWVmdbTK2pTyJy7gTC7lsCY8l0=";

    nativeBuildInputs = [pkg-config];

    buildInputs = [
      # keep-sorted start
      libgit2
      zlib
      zstd
      # keep-sorted end
    ];

    doCheck = false;

    passthru.libraryPath = "lib/libhub.so";
  };
in
  flutter347.buildFlutterApplication (finalAttrs: {
    inherit pname;

    inherit version;

    inherit src;

    autoPubspecLock = "${src}/pubspec.lock";

    customSourceBuilders = {
      rinf = {
        # keep-sorted start
        src,
        version,
        # keep-sorted end
        ...
      }:
        stdenvNoCC.mkDerivation {
          pname = "rinf";

          inherit version;

          inherit src;

          postPatch = let
            fakeCargokitCmake = writeText "FakeCargokit.cmake" ''
              function(apply_cargokit target manifest_dir lib_name any_symbol_name)
                set("''${target}_cargokit_lib" ${rustDep}/${rustDep.passthru.libraryPath} PARENT_SCOPE)
              endfunction()
            '';
          in ''
            cp ${fakeCargokitCmake} cargokit/cmake/cargokit.cmake
          '';

          installPhase = ''
            runHook preInstall

            cp --recursive . $out

            runHook postInstall
          '';

          inherit (src) passthru;
        };

      media_kit_video = {
        # keep-sorted start
        src,
        version,
        # keep-sorted end
        ...
      }:
        stdenvNoCC.mkDerivation {
          pname = "media_kit_video";

          inherit version;

          inherit src;

          dontBuild = true;

          postPatch = ''
            # avoid `mpv.pc`'s private dependency chain; the plugin only needs headers and libmpv
            substituteInPlace linux/CMakeLists.txt \
              --replace-fail "pkg_check_modules(mpv IMPORTED_TARGET mpv)" "
                add_library(PkgConfig::mpv INTERFACE IMPORTED)
                set_target_properties(PkgConfig::mpv PROPERTIES
                  INTERFACE_INCLUDE_DIRECTORIES ${lib.getDev mpv-unwrapped}/include
                  INTERFACE_LINK_LIBRARIES ${lib.getLib mpv-unwrapped}/lib/libmpv.so
                )
                set(mpv_INCLUDE_DIRS ${lib.getDev mpv-unwrapped}/include)
                set(mpv_CFLAGS_OTHER \"\")
              "
          '';

          installPhase = ''
            runHook preInstall

            cp --recursive . $out

            runHook postInstall
          '';

          inherit (src) passthru;
        };
    };

    nativeBuildInputs = [
      # keep-sorted start
      copyDesktopItems
      rinf_cli
      # keep-sorted end
    ];

    buildInputs = [mpv-unwrapped];

    preBuild = "${lib.getExe rinf_cli} gen";

    postInstall = ''
      install -D --mode=644 ${src}/assets/png/app_icon.png $out/share/icons/hicolor/512x512/apps/yaas.png

      # rinf expects its rust symbols to be visible to the process on linux
      patchelf --add-needed libhub.so $out/app/${pname}/yaas
    '';

    desktopItems = [
      (makeDesktopItem {
        name = "yaas";
        desktopName = "YAAS";
        genericName = "Meta Quest sideloader";
        exec = finalAttrs.meta.mainProgram;
        icon = "yaas";
        categories = ["Utility"];
      })
    ];

    extraWrapProgramArgs = [
      "--prefix"
      "PATH"
      ":"
      (lib.makeBinPath [
        # keep-sorted start
        android-tools
        p7zip
        # keep-sorted end
      ])
    ];

    passthru = {
      # expose the nested rust dependencies so nix-update can refresh `cargoHash`
      inherit (rustDep) cargoDeps;

      # upstream only publishes a mutable nightly prerelease; follow `master` instead
      updateScript.command = nix-update-script {
        extraArgs = [
          "--version=branch"
          "--version-regex=^(0-unstable-.+)$"
        ];
      };
    };

    meta = {
      description = "Desktop application for sideloading apps and managing Meta Quest headsets";
      homepage = "https://github.com/skrimix/yaas";

      license = lib.licenses.mit;

      mainProgram = "yaas";

      platforms = ["x86_64-linux"];
    };
  })
