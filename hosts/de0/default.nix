{
  imports = [
    ../common

    # keep-sorted start
    ./features
    ./users
    # keep-sorted end
  ];

  boot.kernelParams = ["console=ttyS0,9600"]; # required for OCI cloud shell serial console output

  networking = {
    hostName = "de0";
    domain = "hilorioze.com";
  };

  hardware.facter.reportPath = ./facter.json;

  system.stateVersion = "25.05";

  nixpkgs.hostPlatform.system = "aarch64-linux";
}
