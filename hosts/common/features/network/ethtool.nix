{pkgs, ...}: {
  environment.systemPackages = [pkgs.ethtool];
}
