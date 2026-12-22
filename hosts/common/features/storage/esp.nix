{
  disko.devices.disk.main.content.partitions.boot = {
    type = "EF00";

    size = "1G";

    content = {
      type = "filesystem";

      format = "vfat";

      mountpoint = "/efi";
      mountOptions = ["noatime"];
    };
  };

  boot.loader = {
    efi.efiSysMountPoint = "/efi";

    systemd-boot.configurationLimit = 2; # one fallback is enough, older generations only fill up the 1 GiB ESP
  };
}
