{pkgs, ...}: {
  boot.loader.systemd-boot.extraFiles = let
    inherit (pkgs) debian-signed-boot;
  in {
    # keep-sorted start
    "EFI/debian/grubx64.efi" = "${debian-signed-boot}/systemd-bootx64.efi"; # shim starts only this name next to it
    "EFI/debian/mmx64.efi" = "${debian-signed-boot}/mmx64.efi";
    "EFI/debian/shimx64.efi" = "${debian-signed-boot}/shimx64.efi";
    # keep-sorted end
  };
}
