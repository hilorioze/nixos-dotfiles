{lib, ...}: {
  imports = [../../../common/features/files/ark.nix];

  xdg.mimeApps.defaultApplications = lib.genAttrs [
    # keep-sorted start
    "application/gzip"
    "application/vnd.ms-cab-compressed"
    "application/vnd.rar"
    "application/x-7z-compressed"
    "application/x-archive"
    "application/x-bcpio"
    "application/x-bzip"
    "application/x-bzip-compressed-tar"
    "application/x-cd-image"
    "application/x-compress"
    "application/x-compressed-tar"
    "application/x-cpio"
    "application/x-cpio-compressed"
    "application/x-iso9660-appimage"
    "application/x-lha"
    "application/x-lrzip-compressed-tar"
    "application/x-lz4-compressed-tar"
    "application/x-lzip-compressed-tar"
    "application/x-lzma"
    "application/x-lzma-compressed-tar"
    "application/x-rar"
    "application/x-source-rpm"
    "application/x-sv4cpio"
    "application/x-sv4crc"
    "application/x-tar"
    "application/x-tarz"
    "application/x-tzo"
    "application/x-xar"
    "application/x-xz"
    "application/x-xz-compressed-tar"
    "application/x-zstd-compressed-tar"
    "application/zip"
    "application/zstd"
    # keep-sorted end
  ] (_: "org.kde.ark.desktop");
}
