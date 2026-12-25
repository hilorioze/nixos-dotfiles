{
  # keep-sorted start
  alsa-lib,
  asar,
  at-spi2-core,
  autoPatchelfHook,
  bash,
  cairo,
  claude-code-with-node,
  cups,
  dbus,
  dpkg,
  expat,
  fetchurl,
  glib,
  gtk3,
  krb5,
  lib,
  libGL,
  libcap_ng,
  libdbusmenu,
  libgbm,
  libnotify,
  libpulseaudio,
  libseccomp,
  libsecret,
  libx11,
  libxcb,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxkbcommon,
  libxrandr,
  makeShellWrapper,
  nspr,
  nss,
  openssh,
  pango,
  pciutils,
  pipewire,
  procps,
  speechd-minimal,
  stdenv,
  systemd,
  vulkan-loader,
  wrapGAppsHook3,
  writers,
  xdg-utils,
  # keep-sorted end
}: let
  sources = lib.importJSON ./sources.json;
in
  stdenv.mkDerivation (finalAttrs: {
    pname = "claude-desktop";

    inherit (sources) version;

    src = fetchurl {
      url = "https://downloads.claude.ai/claude-desktop/apt/stable/pool/main/c/claude-desktop/claude-desktop_${finalAttrs.version}_amd64.deb";

      inherit (sources) hash;
    };

    nativeBuildInputs = [
      # keep-sorted start
      asar
      autoPatchelfHook
      dpkg
      makeShellWrapper
      wrapGAppsHook3
      # keep-sorted end
    ];

    buildInputs = [
      # keep-sorted start
      (lib.getLib stdenv.cc.cc)
      alsa-lib
      at-spi2-core
      cairo
      cups
      dbus
      expat
      glib
      gtk3
      libcap_ng
      libgbm
      libseccomp
      libx11
      libxcb
      libxcomposite
      libxdamage
      libxext
      libxfixes
      libxkbcommon
      libxrandr
      nspr
      nss
      pango
      pipewire
      systemd
      # keep-sorted end
    ];

    runtimeDependencies = map lib.getLib [
      # keep-sorted start
      krb5
      libGL
      libdbusmenu
      libnotify
      libpulseaudio
      libsecret
      pciutils
      pipewire
      speechd-minimal
      # keep-sorted end
    ];

    appendRunpaths = ["${lib.getLib libpulseaudio}/lib"]; # `claude-native-binding.node` opens it itself, and `runtimeDependencies` only reaches executables

    postPatch = let
      # helpers the app starts by absolute path
      helpers = {
        # keep-sorted start
        "/bin/bash" = lib.getExe bash;
        "/bin/ps" = lib.getExe' procps "ps";
        "/usr/bin/busctl" = lib.getExe' systemd "busctl";
        "/usr/bin/pgrep" = lib.getExe' procps "pgrep";
        "/usr/bin/secret-tool" = lib.getExe' libsecret "secret-tool";
        "/usr/bin/ssh" = lib.getExe' openssh "ssh";
        # keep-sorted end
      };
    in ''
      asar extract usr/lib/claude-desktop/resources/app.asar app

      replaceInApp() {
        local files

        mapfile -t files < <(grep --recursive --files-with-matches --fixed-strings --include='*.js' --regexp="$1" app)

        # `substituteInPlace` succeeds without any files
        if ((''${#files[@]} == 0)); then
          echo "no file of the app contains $1" >&2

          exit 1
        fi

        substituteInPlace "''${files[@]}" --replace-fail "$1" "$2"

        # the v8 code cache of a changed file is stale
        for file in "''${files[@]}"; do
          rm --force app/compile-cache/"$(basename "$file")".*.jsc
        done
      }

      ${lib.concatMapAttrsStringSep "\n" (path: helper: ''replaceInApp '"${path}"' '"${helper}"' '') helpers}

      # the app otherwise downloads its own claude code, which doesn't run on nixos
      replaceInApp 'this.localBinaryPath=null,' 'this.localBinaryPath="${lib.getExe claude-code-with-node}",'
    '';

    installPhase = ''
      runHook preInstall

      mkdir --parents $out/lib

      cp --recursive usr/lib/claude-desktop $out/lib/
      cp --recursive usr/share $out/

      resources=$out/lib/claude-desktop/resources

      # keep the files upstream leaves outside of the archive there
      unpacked=$(find $resources/app.asar.unpacked -type f -printf "$PWD/app/%P\n" | paste --serial --delimiters=,)

      rm --recursive $resources/app.asar $resources/app.asar.unpacked
      asar pack $PWD/app $resources/app.asar --unpack "{$unpacked,}"

      # the bundled vulkan loader doesn't find the drivers of nixos
      ln --symbolic --force ${lib.getLib vulkan-loader}/lib/libvulkan.so.1 $out/lib/claude-desktop/libvulkan.so.1

      install -D --mode=644 $resources/linux-mime/com.anthropic.Claude.xml --target-directory=$out/share/mime/packages

      runHook postInstall
    '';

    dontStrip = true;

    dontWrapGApps = true; # wrapped below, together with the electron flags

    preFixup = ''
      makeShellWrapper $out/lib/claude-desktop/claude-desktop $out/bin/${finalAttrs.meta.mainProgram} \
        "''${gappsWrapperArgs[@]}" \
        --suffix PATH : ${lib.makeBinPath [xdg-utils]} \
        --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations --enable-wayland-ime=true}}"
    '';

    passthru.updateScript = writers.writePython3 "update-claude-desktop" {
      doCheck = false; # treefmt already lints the script with ruff
    } (builtins.readFile ./update-claude-desktop.py);

    meta = {
      description = "Desktop application for Claude.ai";
      homepage = "https://claude.ai/download";

      license = lib.licenses.unfree;
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];

      mainProgram = "claude-desktop";

      platforms = ["x86_64-linux"];
    };
  })
