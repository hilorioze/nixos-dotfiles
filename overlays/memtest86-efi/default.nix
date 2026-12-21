final: prev: {
  memtest86-efi = prev.memtest86-efi.overrideAttrs (finalAttrs: oldAttrs: let
    memtestSource = final.lib.importJSON ./source.json;

    userAgent = "Mozilla/5.0 (X11; Linux x86_64)"; # passmark returns 403 to curl
  in {
    inherit (memtestSource) version;

    src = final.fetchzip {
      urls = [
        "https://www.memtest86.com/downloads/memtest86-usb-${finalAttrs.version}.zip"
        "https://www.memtest86.com/downloads/memtest86-usb.zip" # passmark serves the latest build without a version in the url
      ];

      inherit (memtestSource) hash;

      curlOptsList = [
        "--user-agent"
        userAgent
      ];

      stripRoot = false;
    };

    # the memtest86 partition has the boot files even on v12 images without a separate esp
    installPhase = ''
      runHook preInstall

      image=$src/memtest86-usb.img
      offset=$(sfdisk --json $image | jq --exit-status '.partitiontable | .sectorsize * (.partitions[] | select(.name == "MemTest86") | .start)')

      mkdir $out
      mcopy -i $image@@$offset ::/EFI/BOOT/{BOOTX64.efi,blacklist.cfg,unifont.bin} $out/

      runHook postInstall
    '';

    passthru.updateScript = [
      (final.writers.writePython3 "update-memtest86-efi" {
        libraries = with final.python3Packages; [
          # keep-sorted start
          final.atomic-file
          signify
          virt-firmware
          # keep-sorted end
        ];

        doCheck = false; # treefmt already lints the script with ruff
      } (builtins.readFile ./update-memtest86-efi.py))
      userAgent
    ];

    meta = oldAttrs.meta // {platforms = ["x86_64-linux"];};
  });
}
