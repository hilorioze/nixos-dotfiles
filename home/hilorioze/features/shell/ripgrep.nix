{
  programs.ripgrep = {
    enable = true;

    package = null; # `hosts/common` installs it for every account

    arguments = [
      # keep-sorted start
      "--glob=!**/.git/**"
      "--hidden"
      "--smart-case"
      # keep-sorted end
    ];
  };
}
