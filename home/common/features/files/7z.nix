{
  # keep-sorted start
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  home.packages = with pkgs; [
    _7zz

    # ark looks for `7z`, while `_7zz` only installs `7zz`
    (linkFarm "7z" {"bin/7z" = lib.getExe _7zz;})
  ];
}
