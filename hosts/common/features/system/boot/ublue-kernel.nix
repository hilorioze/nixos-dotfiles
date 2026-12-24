{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  boot = {
    kernelModules = ["ntsync"]; # nothing loads it on demand, and without `/dev/ntsync` proton falls back to slower synchronization

    # the kernel lacks these drivers
    initrd.availableKernelModules = {
      # keep-sorted start
      pcips2 = lib.mkForce false;
      xhci_pci_prom21 = lib.mkForce false; # `xhci_pci` serves these controllers when it's disabled
      # keep-sorted end
    };

    kernelPackages = pkgs.linuxPackagesFor pkgs.ublue-kernel;

    kernelParams = ["efi_pstore.pstore_disable=0"]; # the kernel is built with it off, and a panic log is lost on reboot
  };

  hardware.nvidia.package = let
    inherit (config.boot.kernelPackages.kernel) nvidia nvidiaSource;

    driver = config.boot.kernelPackages.nvidiaPackages.mkDriver {
      inherit (nvidiaSource) version;

      sha256_64bit = nvidiaSource.hash;
      openSha256 = nvidiaSource.openHash;
      settingsSha256 = nvidiaSource.settingsHash;

      usePersistenced = false;
    };
  in
    driver.overrideAttrs (oldAttrs: {
      passthru =
        oldAttrs.passthru
        // {
          open = nvidia; # the modules signed along with the kernel
        };
    });
}
