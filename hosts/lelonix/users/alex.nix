{
  imports = [../../common/users/alex.nix];

  users.users.alex.extraGroups = [
    # keep-sorted start
    "libvirtd"
    "steam-library"
    # keep-sorted end
  ];

  home-manager.users.alex.imports = [../../../home/alex/hosts/lelonix];
}
