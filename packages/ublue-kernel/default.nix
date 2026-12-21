{
  # keep-sorted start
  fetchurl,
  kmod,
  lib,
  libarchive,
  stdenv,
  writers,
  # keep-sorted end
  # what the kernel is built with; nixos checks it before enabling what depends on it
  features ? {
    efiBootStub = true;
    ia32Emulation = true;
  },
  ...
}: let
  sources = lib.importJSON ./sources.json;
in
  stdenv.mkDerivation (finalAttrs: {
    pname = "ublue-kernel";

    version = "${finalAttrs.passthru.modDirVersion}+nvidia-${sources.nvidia.version}";

    srcs = let
      fetchLayer = image: digest:
        fetchurl {
          name = "${image}.tar.gz";
          url = "https://ghcr.io/v2/ublue-os/${image}/blobs/sha256:${digest}";

          sha256 = digest;

          curlOptsList = [
            "--header"
            "Authorization: Bearer QQ==" # ghcr wants a token even for public images, but accepts any
          ];
        };
    in [
      (fetchLayer "akmods" sources.kernel.layerDigest)
      (fetchLayer "akmods-nvidia-open" sources.nvidiaModules.layerDigest)
    ];

    sourceRoot = ".";

    outputs = [
      "out" # the first output is the default one

      "nvidia"
    ];

    nativeBuildInputs = [
      # keep-sorted start
      kmod
      libarchive
      # keep-sorted end
    ];

    installPhase = ''
      runHook preInstall

      release=${finalAttrs.passthru.modDirVersion}
      modules=lib/modules/$release

      bsdtar --extract --file kernel-rpms/kernel-core-$release.rpm
      bsdtar --extract --file kernel-rpms/kernel-modules-$release.rpm
      bsdtar --extract --file rpms/kmods/kmod-nvidia-$release-${sources.nvidia.version}-*.rpm

      install -D --mode=644 $modules/vmlinuz $out/${finalAttrs.passthru.target}
      install -D --mode=644 $modules/config $out/config

      mkdir --parents $out/$modules $nvidia/$modules

      cp --recursive $modules/kernel $modules/modules.{order,builtin,builtin.modinfo} $out/$modules
      cp --recursive $modules/extra/nvidia $nvidia/$modules

      # depmod doesn't match paths with `..` (the amdgpu display tests), and nixos then takes those modules for external ones
      sed --in-place --regexp-extended ':a; s|[^/]+/\.\./||; ta' $out/$modules/modules.order

      # nixos merges the kmodigest certificates of the modules; the vendor signed these without any; create empty ones
      touch $out/$modules/modules.cer
      for module in $nvidia/$modules/nvidia/*.ko.xz; do
        touch ''${module%.xz}.cer
      done

      # the rpms leave the module index to the installer; nixos regenerates it only when it adds modules of its own, as the nvidia ones
      depmod --basedir=$out $release

      runHook postInstall
    '';

    # keep the signed modules intact
    dontStrip = true;
    dontPatchELF = true;

    passthru = {
      inherit features stdenv;

      nvidiaSource = sources.nvidia;

      modDirVersion = sources.kernel.version;

      target = "bzImage";

      buildDTBs = false; # `hardware.deviceTree.enable` defaults to it

      kernelAtLeast = lib.versionAtLeast sources.kernel.version;
      kernelOlder = lib.versionOlder sources.kernel.version;

      configfile = "${finalAttrs.finalPackage}/config";

      # the systemd initrd includes `kmod` only for kernels with modules
      config = {
        isSet = option: option == "MODULES";
        isYes = option: option == "MODULES";
      };

      updateScript = writers.writePython3 "update-ublue-kernel" {
        doCheck = false; # treefmt already lints the script with ruff
      } (builtins.readFile ./update-ublue-kernel.py);
    };

    meta = {
      description = "Kernel and modules signed by Universal Blue";
      homepage = "https://github.com/ublue-os/akmods";

      license = lib.licenses.gpl2Only;
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];

      platforms = ["x86_64-linux"];
    };
  })
