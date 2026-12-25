{
  # keep-sorted start
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  options.programs.pear-desktop.package = lib.mkPackageOption pkgs "pear-desktop" {};
}
