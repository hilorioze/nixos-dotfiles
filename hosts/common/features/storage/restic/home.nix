{
  imports = [./restic.nix];

  services.restic.snapshot = {
    paths = ["/home"];

    exclude = [
      # keep-sorted start
      "/home/*/.local/share/Steam/steamapps/common"
      "/home/*/.local/share/Steam/steamapps/downloading"
      "/home/*/.local/share/Steam/steamapps/shadercache"
      "/home/*/.local/share/flatpak"
      "/home/*/Games"
      # keep-sorted end
    ];
  };
}
