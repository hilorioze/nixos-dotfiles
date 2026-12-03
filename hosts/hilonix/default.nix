{
  # keep-sorted start
  inputs,
  modulesPath,
  # keep-sorted end
  ...
}: {
  imports = [
    # keep-sorted start
    "${inputs.nixos-hardware}/common/gpu/nvidia/ampere"
    "${modulesPath}/installer/scan/not-detected.nix"
    # keep-sorted end

    # keep-sorted start
    inputs.nixos-hardware.nixosModules.common-cpu-amd
    inputs.nixos-hardware.nixosModules.common-cpu-amd-pstate
    inputs.nixos-hardware.nixosModules.common-cpu-amd-raphael-igpu
    inputs.nixos-hardware.nixosModules.common-gpu-nvidia # prime
    inputs.nixos-hardware.nixosModules.common-pc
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

    initrd.availableKernelModules = ["i2c_piix4"];
    extraModprobeConfig = "softdep amdgpu pre: i2c_piix4"; # keep the i2c bus number of the memory sensors the same on every boot; ksystemstats names them by it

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

  networking = {
    hostName = "hilonix";
    domain = "hilorioze.com";
  };

  hardware = {
    amdgpu.initrd.enable = true; # keep the card numbers of both gpus the same on every boot; ksystemstats names its sensors by them

    nvidia = {
      videoAcceleration = false; # keep host va-api users off the passthrough gpu

      powerManagement = {
        enable = true; # enable power management through systemd (sleep, hibernation, etc.)

        finegrained = true;
      };

      prime = {
        amdgpuBusId = "PCI:12:0:0";
        nvidiaBusId = "PCI:1:0:0";
      };
    };
  };

  system.stateVersion = "26.05";

  nixpkgs.hostPlatform.system = "x86_64-linux";
}
