{
  imports = [
    ../common

    # keep-sorted start
    ./features
    ./users
    # keep-sorted end
  ];

  networking = {
    hostName = "fakesynology-nixos";
    domain = "hilorioze.com";
  };

  hardware.facter.reportPath = ./facter.json;

  system.stateVersion = "26.05";

  nixpkgs.hostPlatform.system = "x86_64-linux";
}
