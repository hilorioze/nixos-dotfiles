{pkgs, ...}: {
  environment.systemPackages = [pkgs.dmidecode];
}
