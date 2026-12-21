{
  # keep-sorted start
  config,
  pkgs,
  # keep-sorted end
  ...
}: {
  # secure boot rejects the unsigned memtest86+ from `memtest86.enable`; use passmark's microsoft-signed build
  boot.loader.systemd-boot = {
    extraEntries."memtest86.conf" = ''
      title MemTest86

      efi /EFI/memtest86/BOOTX64.efi

      sort-key ${config.boot.loader.systemd-boot.memtest86.sortKey}
    '';

    extraFiles = let
      inherit (pkgs) memtest86-efi;
    in {
      # keep-sorted start
      "EFI/memtest86/BOOTX64.efi" = "${memtest86-efi}/BOOTX64.efi";
      "EFI/memtest86/blacklist.cfg" = "${memtest86-efi}/blacklist.cfg";
      "EFI/memtest86/unifont.bin" = "${memtest86-efi}/unifont.bin";
      # keep-sorted end
    };
  };
}
