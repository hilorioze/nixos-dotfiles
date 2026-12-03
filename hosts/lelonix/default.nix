{
  # keep-sorted start
  inputs,
  modulesPath,
  pkgs,
  # keep-sorted end
  ...
}: {
  imports = [
    # keep-sorted start
    "${inputs.nixos-hardware}/common/gpu/nvidia/ampere"
    "${modulesPath}/installer/scan/not-detected.nix"
    # keep-sorted end

    # the `lenovo-legion-16iah7h` profile also adds the unsigned `legion_laptop` module
    # keep-sorted start
    inputs.nixos-hardware.nixosModules.common-cpu-intel
    inputs.nixos-hardware.nixosModules.common-gpu-nvidia # prime
    inputs.nixos-hardware.nixosModules.common-pc-laptop
    inputs.nixos-hardware.nixosModules.common-pc-ssd
    # keep-sorted end

    ../common

    # keep-sorted start
    ./features
    ./users
    # keep-sorted end
  ];

  boot = {
    binfmt.emulatedSystems = ["aarch64-linux"];

    initrd.availableKernelModules = ["i2c_i801"];
    extraModprobeConfig = "softdep i915 pre: i2c_i801"; # keep the i2c bus number of the memory sensor the same on every boot; ksystemstats names it by that

    loader.efi = {
      efiSysMountPoint = "/efi";

      canTouchEfiVariables = true;
    };
  };

  fileSystems = {
    "/efi" = {
      device = "/dev/disk/by-partlabel/EFI";

      fsType = "vfat";

      options = [
        # keep-sorted start
        "noatime"
        "umask=0027"
        # keep-sorted end
      ];
    };

    "/" = {
      device = "/dev/disk/by-partlabel/nixos";

      fsType = "btrfs";

      options = [
        # keep-sorted start
        "compress=zstd:1"
        "noatime"
        # keep-sorted end
      ];
    };

    "/mnt/vol" = {
      device = "/dev/disk/by-partlabel/vol";

      fsType = "ntfs-3g"; # never use `ntfs3` here; it honors wsl `$LX*` extended attributes and breaks shared access

      options = [
        # ntfs-3g mounts world-accessible by default; no additional access-control options needed
        # keep-sorted start
        "big_writes"
        "noatime"
        "nofail"
        "windows_names"
        # keep-sorted end
      ];
    };

    "/mnt/Ventoy" = {
      device = "/dev/disk/by-partlabel/Ventoy";

      fsType = "exfat";

      options = [
        # keep-sorted start
        "noatime"
        "noauto"
        "nofail"
        "umask=0000"
        # keep-sorted end
      ];
    };
  };

  swapDevices = [
    {
      device = "/dev/disk/by-partlabel/swap";

      discardPolicy = "both";
    }
  ];

  console = {
    earlySetup = true;

    font = "${pkgs.terminus_font}/share/consolefonts/ter-i32b.psf.gz"; # the kernel has no built-in font large enough for this display
  };

  networking = {
    hostName = "lelonix";
    domain = "hilorioze.com";
  };

  hardware.nvidia = {
    dynamicBoost.enable = true;

    powerManagement.enable = true;

    prime = {
      intelBusId = "PCI:0:2:0";
      nvidiaBusId = "PCI:1:0:0";
    };
  };

  services = {
    thermald.enable = true;

    xserver.dpi = 189;
  };

  system.stateVersion = "25.11";

  nixpkgs.hostPlatform.system = "x86_64-linux";
}
