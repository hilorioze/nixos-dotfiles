{
  # keep-sorted start
  config,
  lib,
  # keep-sorted end
  ...
}: {
  services.postgresql = {
    enable = true;

    authRules = lib.mkBefore ["local all postgres peer map=postgres"];
    authentication = lib.mkForce (lib.concatStringsSep "\n" config.services.postgresql.authRules); # exclude the default rules nixpkgs appends for all users
  };
}
