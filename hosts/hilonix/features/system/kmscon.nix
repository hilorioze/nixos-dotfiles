{lib, ...}: {
  imports = [../../../common/features/system/kmscon.nix];

  services.kmscon.config.font-size = lib.mkForce 16; # stylix sets points, and kmscon takes pixels
}
