{
  imports = [./restic.nix];

  services.restic.snapshot = {
    paths = ["/home"];

    exclude = [
      # keep-sorted start
      "/home/*/.local/share/flatpak"
      "/home/*/Games"
      # keep-sorted end
    ];
  };
}
