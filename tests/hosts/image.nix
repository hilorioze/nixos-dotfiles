# boots an installer image in a window, from a virtual cd
{
  # keep-sorted start
  configuration,
  hostPkgs,
  # keep-sorted end
}: let
  qemuCommon = import "${hostPkgs.path}/nixos/lib/qemu-common.nix" {inherit (hostPkgs) lib stdenv;};
in
  hostPkgs.writeShellApplication {
    name = "testbed-${configuration.config.networking.hostName}";

    text = ''
      ${qemuCommon.qemuBinary hostPkgs.qemu} -m 8192 -smp 4 -vga none -device virtio-vga,xres=1920,yres=1080 -cdrom ${configuration.config.system.build.isoImage}/iso/${configuration.config.image.fileName} "$@"
    '';
  }
