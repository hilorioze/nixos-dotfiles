{inputs, ...}: {
  imports = [inputs.disko.nixosModules.disko];

  disko.devices.disk.main = {
    device = "/dev/sda";

    content = {
      type = "gpt";

      partitions = {
        boot = {
          type = "EF00";

          size = "1G";

          content = {
            type = "filesystem";

            format = "vfat";

            mountpoint = "/efi";
            mountOptions = ["noatime"];
          };
        };

        root = {
          size = "100%";

          content = {
            type = "btrfs";

            subvolumes = let
              mountOptions = [
                # keep-sorted start
                "compress=zstd"
                "noatime"
                # keep-sorted end
              ];
            in {
              # keep-sorted start block=yes newline_separated=yes
              # a subvolume of its own stays out of snapshots of `/`
              "/nix" = {
                mountpoint = "/nix";
                inherit mountOptions;
              };

              "/root" = {
                mountpoint = "/";
                inherit mountOptions;
              };
              # keep-sorted end
            };
          };
        };
      };
    };
  };

  # systemd's own rules make these nested subvolumes, and a snapshot of `/` holds only an empty directory in place of each
  systemd.tmpfiles.rules = [
    # keep-sorted start
    "d /home 0755 root root -"
    "d /var/lib/machines 0700 root root -"
    # keep-sorted end
  ];

  services.btrfs.autoScrub.enable = true;
}
