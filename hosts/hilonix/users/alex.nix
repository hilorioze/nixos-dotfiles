{
  imports = [../../common/users/alex.nix];

  users.users.alex.extraGroups = ["steam-library"];

  home-manager.users.alex.imports = [../../../home/alex/hosts/hilonix];
}
