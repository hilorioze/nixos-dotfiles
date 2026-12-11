{
  # keep-sorted start
  inputs,
  pkgs,
  # keep-sorted end
  ...
}: {
  nix = {
    monitored.package = pkgs.nix-monitored.override {nix = inputs.determinate-nix.packages.${pkgs.stdenv.hostPlatform.system}.default;}; # nix-monitored wraps the system nix

    settings.eval-cores = 0; # evaluate on every core (speeds up evaluation)
  };
}
