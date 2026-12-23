{config, ...}: {
  sops.secrets."users/alex/hashed-password".neededForUsers = true;

  users.users.alex = {
    isNormalUser = true;

    extraGroups = [
      # keep-sorted start
      "gamemode"
      "libvirtd"
      "networkmanager"
      "steam-library"
      "tss" # required by age-plugin-tpm
      "wheel"
      # keep-sorted end
    ];

    hashedPasswordFile = config.sops.secrets."users/alex/hashed-password".path;
  };

  home-manager.users.alex.imports = [../../../home/alex];
}
