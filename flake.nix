{
  nixConfig = {
    # keep-sorted start block=yes newline_separated=yes
    always-allow-substitutes = true;

    extra-substituters = [
      # https://cache.nixos.org has priority 40
      "https://nix-cache.hilorioze.com?priority=41"
      "https://cache.nixos-cuda.org?priority=42"
      "https://nix-community.cachix.org?priority=43"
      "https://install.determinate.systems?priority=44"
    ];

    extra-trusted-public-keys = [
      "nix-cache.hilorioze.com-1:vKKWGjVDgXl/TXbUWuPWTnDhhDit6hqkTcuoGfter5Y="
      "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="

      # keep-sorted start numeric=yes
      "cache.flakehub.com-3:hJuILl5sVK4iKm86JzgdXW12Y2Hwd5G07qKtHTOcDCM="
      "cache.flakehub.com-4:Asi8qIv291s0aYLyH6IOnr5Kf6+OF14WVjkE6t3xMio="
      "cache.flakehub.com-5:zB96CRlL7tiPtzA9/WKyPkp3A2vqxqgdgyTVNGShPDU="
      "cache.flakehub.com-6:W4EGFwAGgBj3he7c5fNh9NkOXw0PUVaxygCVKeuvaqU="
      "cache.flakehub.com-7:mvxJ2DZVHn/kRxlIaxYNMuDG1OvMckZu32um1TadOR8="
      "cache.flakehub.com-8:moO+OVS0mnTjBTcOUh2kYLQEd59ExzyoW1QgQ8XAARQ="
      "cache.flakehub.com-9:wChaSeTI6TeCuV/Sg2513ZIM9i0qJaYsF+lZCXg0J6o="
      "cache.flakehub.com-10:2GqeNlIp6AKp4EF2MVbE1kBOp9iBSyo0UPR9KoR0o1Y="
      # keep-sorted end
    ];
    # keep-sorted end
  };

  inputs = {
    # keep-sorted start block=yes newline_separated=yes
    flake-parts.url = "github:hercules-ci/flake-parts";

    import-tree.url = "github:vic/import-tree";
    # keep-sorted end

    # keep-sorted start block=yes newline_separated=yes
    deploy-rs = {
      url = "github:serokell/deploy-rs";

      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";

      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixpkgs-unstable-small.url = "github:nixos/nixpkgs/nixos-unstable-small";

    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";

    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";
    # keep-sorted end

    # keep-sorted start block=yes newline_separated=yes
    authentik-nix.url = "github:nix-community/authentik-nix"; # keep their inputs for binary cache

    claude-code-wakatime = {
      url = "github:wakatime/claude-code-wakatime";

      flake = false;
    };

    claude-plugins-official = {
      url = "github:anthropics/claude-plugins-official";

      flake = false;
    };

    cstrike-mod.url = "github:hilorioze/cstrike-mod"; # keep their inputs for binary cache

    determinate-nix.url = "https://flakehub.com/f/DeterminateSystems/nix-src/3.*"; # the latest 3.x release; `main` carries unreleased changes

    disko = {
      url = "github:nix-community/disko/latest";

      inputs.nixpkgs.follows = "nixpkgs";
    };

    firefox-addons = {
      url = "gitlab:rycee/nur-expressions?dir=pkgs/firefox-addons";

      inputs.nixpkgs.follows = "nixpkgs";
    };

    freesmlauncher = {
      url = "github:FreesmTeam/FreesmLauncher";

      inputs.nixpkgs.follows = "nixpkgs";
    };

    hermes-agent = {
      url = "github:NousResearch/hermes-agent/v1.0.5"; # a release tag; `main` takes dozens of commits a day

      inputs.nixpkgs.follows = "nixpkgs-unstable"; # node of upstream's own nixpkgs pin segfaults building the tui on aarch64
    };

    hilot.url = "github:hilorioze/hilot/v0.4.1"; # keep their inputs for binary cache

    mud.url = "github:hilorioze/mud"; # keep their inputs for binary cache

    niks3 = {
      url = "github:Mic92/niks3";

      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    nix-flatpak.url = "github:gmodena/nix-flatpak";

    nix-gaming = {
      url = "github:fufexan/nix-gaming";

      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-index-database = {
      url = "github:nix-community/nix-index-database";

      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-monitored = {
      url = "github:ners/nix-monitored";

      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-vscode-extensions.url = "github:nix-community/nix-vscode-extensions"; # keep upstream's tested nixpkgs pin for its own outputs and extension fixes

    nixos-hardware.url = "github:NixOS/nixos-hardware";

    plasma-manager = {
      url = "github:nix-community/plasma-manager";

      inputs = {
        nixpkgs.follows = "nixpkgs";

        home-manager.follows = "home-manager";
      };
    };

    silent-sddm = {
      url = "github:uiriansan/SilentSDDM";

      inputs.nixpkgs.follows = "nixpkgs";
    };

    simple-nixos-mailserver = {
      url = "gitlab:simple-nixos-mailserver/nixos-mailserver/nixos-26.11";

      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";

      inputs.nixpkgs.follows = "nixpkgs";
    };

    steam-config-nix = {
      url = "github:different-name/steam-config-nix";

      inputs.nixpkgs.follows = "nixpkgs";
    };

    stylix.url = "github:nix-community/stylix/release-26.11"; # keep their inputs for binary cache
    # keep-sorted end
  };

  outputs = inputs @ {
    # keep-sorted start
    deploy-rs,
    flake-parts,
    nixpkgs,
    # keep-sorted end
    ...
  }: let
    inherit (nixpkgs) lib;
    lib' = import ./lib {inherit lib;};
  in
    flake-parts.lib.mkFlake {inherit inputs;} {
      systems = [
        # keep-sorted start
        "aarch64-linux"
        "x86_64-linux"
        # keep-sorted end
      ];

      perSystem = {pkgs, ...}: let
        pkgs' = pkgs.extend inputs.self.overlays.default;

        installerImages = lib.filterAttrs (_name: configuration: configuration.config.system.build ? isoImage) inputs.self.nixosConfigurations;

        # each host booted in a vm; one of another architecture runs emulated
        hostTests = lib.mapAttrs (_name: configuration:
          import ./tests/hosts {
            inherit configuration;

            hostPkgs = pkgs;
          }) (removeAttrs inputs.self.nixosConfigurations (lib.attrNames installerImages));
      in {
        apps = let
          mkApp = package: {
            program = lib.getExe package;

            meta.description = package.meta.description;
          };
        in {
          # keep-sorted start
          devenv = mkApp pkgs'.devenv; # expose the overlaid devenv package to `.github/workflows/{test-devenv,update-devenv-lock}.yaml`
          nix-update = mkApp pkgs'.nix-update; # expose the locally patched nix-update package to `.github/workflows/update-packages.yaml`
          # keep-sorted end
        };

        checks = lib.mapAttrs' (name: test: lib.nameValuePair "vm-${name}" test) hostTests;

        packages =
          import ./packages {
            inherit lib;

            pkgs = pkgs';
          }
          // {
            inherit (pkgs') memtest86-efi; # include the overlay in `update-packages.yaml`
          };

        legacyPackages =
          # nixpkgs packages as the overlays leave them
          {
            # keep-sorted start
            niks3 = pkgs'.unstablePkgs.niks3; # nixpkgs' niks3 client for the workflows
            playwright-mcp = pkgs'.unstablePkgs.playwright-mcp; # the patchright build for the agentboxes' mcpproxy
            # keep-sorted end
          }
          # each host in a window beside the stand-in for the internet; not apps: nix-monitored's `nix run` builds its target as a package first; not packages: the workflows build and update those
          // lib.mapAttrs' (name: test: lib.nameValuePair "testbed:${name}" test.driverInteractive) hostTests
          # each installer image in a window, booted from the image itself
          // lib.mapAttrs' (name: configuration:
            lib.nameValuePair "testbed:${name}" (import ./tests/hosts/image.nix {
              inherit configuration;

              hostPkgs = pkgs;
            }))
          installerImages;
      };

      flake = {config, ...}: let
        mkNixosSystem = modules:
          lib.nixosSystem {
            specialArgs = {
              inherit inputs;
              inherit lib';

              outputs = config;
            };

            inherit modules;
          };

        mkDeployNode = nixosConfiguration: let
          inherit (nixosConfiguration) pkgs;

          # keep the pinned deploy-rs lib, but use nixpkgs' cached binary to avoid rebuilding deploy-rs from source
          deployLib =
            (
              deploy-rs.overlays.default
              (
                pkgs
                // {
                  deploy-rs = {
                    inherit (pkgs) deploy-rs;
                  };
                }
              )
              pkgs
            ).deploy-rs.lib;
        in {
          hostname = nixosConfiguration.config.networking.fqdn;

          sshUser = nixosConfiguration.config.users.users.deployer.name;

          # reuse one authenticated connection during deployment
          sshOpts = [
            "-o"
            "ControlMaster=auto"
            "-o"
            "ControlPersist=10m"
            "-o"
            "ControlPath=~/.ssh/deploy-rs-%C"
          ];

          profiles.system =
            {
              user = "root";

              path = let
                profile = deployLib.activate.nixos nixosConfiguration;
              in
                if nixosConfiguration.config.system.deployGuard == null
                then profile
                else
                  import ./packages/deploy-rs-guard/activation.nix {
                    inherit lib pkgs profile;
                    inherit (nixosConfiguration.config.system.deployGuard) checkHealth recoverServices;
                  };
            }
            # the guard waits for healthy services before and after the switch and holds the confirmation until they answer
            // lib.optionalAttrs (nixosConfiguration.config.system.deployGuard != null) {
              activationTimeout = 900;
              confirmTimeout = 600;
            };
        };
      in {
        lib = lib';

        nixosModules = import ./modules/nixos;
        homeModules = import ./modules/home-manager;

        overlays.default = lib.composeManyExtensions (import ./overlays {inherit inputs;});

        nixosConfigurations = lib.listToAttrs (map (host: let
          nixosConfiguration = mkNixosSystem [host];
        in
          lib.nameValuePair nixosConfiguration.config.networking.hostName nixosConfiguration) [
          # keep-sorted start
          ./hosts/cex-nixos
          ./hosts/de0
          ./hosts/fakesynology-nixos
          ./hosts/hel0
          ./hosts/hilonix
          ./hosts/hisonix
          ./hosts/lelonix
          ./hosts/se0
          # keep-sorted end
        ]);

        deploy.nodes = lib.mapAttrs (_name: mkDeployNode) (lib.filterAttrs (_name: nixosConfiguration: !(nixosConfiguration.config.system.build ? isoImage)) config.nixosConfigurations); # skip the iso
      };
    };
}
