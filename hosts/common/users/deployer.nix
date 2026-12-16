{
  # keep-sorted start
  config,
  pkgs,
  # keep-sorted end
  ...
}: {
  users = {
    groups.deployer = {};

    users.deployer = {
      isSystemUser = true;

      createHome = true;
      home = "/var/lib/deployer";

      group = config.users.groups.deployer.name;

      shell = pkgs.bash; # `nix copy` over `ssh-ng` requires a real shell

      openssh.authorizedKeys.keys = [
        # keep-sorted start
        "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBMc64ALZXbsXv9hW5E08eKsZ6U8EZ5SejvmK5Kzh4ibtFxlDpyoXGpRyQhW7h2mBCXRbOOA6LWyhho658OiOh+M= agent@hilonix"
        "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBNVKWA6NZtLuLHG6MW47MG6wnsgP4OMyKMJLxz86gshMnfGfRBNoLqdAV0jR0woMne+hwb3l1nhDvPUKX0oEYRg= agent@lelonix"
        "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAIGuhtLQydHgRNOPGqel/FI2vQ9JtgHN9afnoi2dMnw3EAAAABHNzaDo= hilorioze@hilorioze.com" # required for deploys from local machines
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIlG1hkJk8vgKjLRHmYF9vVtDF1H7Pz9WuhA/fEwn3Mz deployer@nixos-dotfiles"
        # keep-sorted end
      ];
    };
  };

  nix.settings.trusted-users = [config.users.users.deployer.name]; # deploys copy closures built and left unsigned on the deploying machine

  security.sudo.extraRules = [
    {
      users = [config.users.users.deployer.name];

      commands = [
        # keep-sorted start block=yes newline_separated=yes
        {
          command = "/nix/store/*/activate-rs"; # deploy-rs activation helper

          options = ["NOPASSWD"];
        }

        {
          command = "/run/current-system/sw/bin/rm ^/tmp/deploy-rs-canary-[a-z0-9]{32}$"; # magic rollback confirmation

          options = ["NOPASSWD"];
        }
        # keep-sorted end
      ];
    }
  ];
}
