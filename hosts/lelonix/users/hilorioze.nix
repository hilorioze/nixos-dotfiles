{
  sops.secrets."users/hilorioze/hashed-password".sopsFile = ../secrets.yaml;

  users.users.hilorioze.extraGroups = [
    # keep-sorted start
    "dialout"
    "gamemode"
    "games"
    "libvirtd"
    "networkmanager"
    "tss" # required by age-plugin-tpm
    "uinput" # required by deadlocked
    # keep-sorted end
  ];

  home-manager.users.hilorioze.imports = [../../../home/hilorioze/hosts/lelonix];
}
