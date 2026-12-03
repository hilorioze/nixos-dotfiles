{
  # keep-sorted start
  dpkg,
  fetchurl,
  lib,
  stdenvNoCC,
  # keep-sorted end
}:
stdenvNoCC.mkDerivation {
  pname = "debian-signed-boot";

  version = "262.2-1"; # systemd-boot's

  srcs = [
    (fetchurl {
      url = "https://snapshot.debian.org/archive/debian/20260622T023321Z/pool/main/s/shim-signed/shim-signed_1.51+16.1-2_amd64.deb";

      hash = "sha256-mThowxzKPqsFSgxRwSSkqLOQT0n7AC/rSwnLlBUgDnQ=";
    })

    (fetchurl {
      url = "https://snapshot.debian.org/archive/debian/20260403T203237Z/pool/main/s/shim-helpers-amd64-signed/shim-helpers-amd64-signed_1+16.1+2_amd64.deb";

      hash = "sha256-am00BxD/wGcZivM3hdHgSDayzA0lnsSwgKBmBNMzqMs=";
    })

    (fetchurl {
      url = "https://snapshot.debian.org/archive/debian/20261105T203824Z/pool/main/s/systemd-boot-efi-amd64-signed/systemd-boot-efi-amd64-signed_262.2-1_amd64.deb";

      hash = "sha256-uXLGZvPXaJnnAv4nhlv12iALkW579HOcaayg78ecbUw=";
    })
  ];

  nativeBuildInputs = [dpkg];

  unpackPhase = ''
    runHook preUnpack

    for src in $srcs; do
      dpkg-deb --extract $src .
    done

    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    install -D --mode=644 usr/lib/shim/shimx64.efi.signed $out/shimx64.efi
    install -D --mode=644 usr/lib/shim/mmx64.efi.signed $out/mmx64.efi
    install -D --mode=644 usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed $out/systemd-bootx64.efi

    runHook postInstall
  '';

  dontFixup = true; # keep the signed binaries intact

  passthru.skipUpdate = true; # three debian packages with their own versions

  meta = {
    description = "Shim, MokManager and systemd-boot signed for Secure Boot by Microsoft and Debian";
    homepage = "https://wiki.debian.org/SecureBoot";

    license = [
      # keep-sorted start
      lib.licenses.bsd2
      lib.licenses.lgpl21Plus
      # keep-sorted end
    ];
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];

    platforms = ["x86_64-linux"];
  };
}
