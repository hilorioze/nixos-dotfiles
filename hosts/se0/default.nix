{
  imports = [
    ../common

    # keep-sorted start
    ./features
    ./users
    # keep-sorted end
  ];

  boot = {
    # required for OCI cloud shell serial console output
    kernelParams = ["console=ttyS0,9600"];

    loader = {
      efi.efiSysMountPoint = "/efi";

      systemd-boot.configurationLimit = 2; # one fallback is enough, older generations only fill up the 1 GiB ESP
    };
  };

  zramSwap.enable = true; # a nix evaluation of a system, such as an agentbox's install or deploy, takes over 2 GiB on top of the services, and its heap compresses well

  networking = {
    hostName = "se0";
    domain = "hilorioze.com";
  };

  hardware.facter.reportPath = ./facter.json;

  system.stateVersion = "26.11";

  nixpkgs.hostPlatform.system = "aarch64-linux";
}
