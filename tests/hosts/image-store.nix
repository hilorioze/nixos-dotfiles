# a disk with container images loaded, for a guest of any architecture to run from; `podman load` in an emulated guest takes twenty minutes
{
  # keep-sorted start
  archives,
  hostPkgs,
  # keep-sorted end
}: let
  inherit (hostPkgs) lib vmTools;
in
  # the layers' files belong to users a build sandbox can't change them to, so root of a vm unpacks them
  vmTools.runInLinuxVM (hostPkgs.runCommand "host-vm-check-image-store" {
      nativeBuildInputs = with hostPkgs; [
        # keep-sorted start
        e2fsprogs
        skopeo
        util-linux
        # keep-sorted end
      ];

      memSize = 4096;

      preVM = vmTools.createEmptyImage {
        size = 32 * 1024; # grows as it fills

        fullName = "host-vm-check-image-store";
      };
    } ''
      mkfs.ext4 -L image-store /dev/vda
      mkdir /mnt
      mount /dev/vda /mnt

      # skopeo unpacks the archives in there, more than the vm's memory holds
      mkdir /mnt/tmp
      ln --symbolic /mnt/tmp /var/tmp

      ${lib.concatMapStringsSep "\n" (archive: "skopeo --insecure-policy copy docker-archive:${archive} 'containers-storage:[overlay@/mnt/storage+/run/storage]${archive.imageName}:${archive.imageTag}'") archives}

      rm --recursive /mnt/tmp
      umount --recursive /mnt # skopeo leaves the store mounted over itself
    '')
