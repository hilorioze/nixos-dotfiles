{
  sops.secrets."users/hilorioze/hashed-password".sopsFile = ../secrets.yaml;

  users.users.hilorioze.extraGroups = [
    # keep-sorted start
    "dialout"
    "gamemode"
    "libvirtd"
    "networkmanager"
    "podman"
    "steam-library"
    "tss" # required by ssh-tpm-agent and age-plugin-tpm
    "uinput" # required by deadlocked
    "wireshark"
    # keep-sorted end
  ];

  home-manager.users.hilorioze.imports = [../../../home/hilorioze/hosts/hilonix];
}
