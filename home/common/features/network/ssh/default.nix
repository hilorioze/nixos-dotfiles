{
  programs.ssh = {
    enable = true;

    enableDefaultConfig = false; # its default is already deprecated and home-manager recommends setting it to `false`
  };
}
