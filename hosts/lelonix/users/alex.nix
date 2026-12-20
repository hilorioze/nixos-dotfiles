{
  imports = [../../common/users/alex.nix];

  users.users.alex.extraGroups = ["libvirtd"];

  home-manager.users.alex.imports = [../../../home/alex/hosts/lelonix];
}
