{
  imports = [
    ../common

    # keep-sorted start
    ./features
    ./users
    # keep-sorted end
  ];

  boot.kernelParams = ["console=ttyS0,9600"]; # required for OCI cloud shell serial console output

  zramSwap.enable = true; # a nix evaluation of a system, such as an agentbox's install or deploy, takes over 2 GiB on top of the services, and its heap compresses well

  networking = {
    hostName = "se0";
    domain = "hilorioze.com";
  };

  hardware.facter.reportPath = ./facter.json;

  system.stateVersion = "26.11";

  nixpkgs.hostPlatform.system = "aarch64-linux";
}
