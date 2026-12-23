{
  # keep-sorted start
  config,
  inputs,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  # nixpkgs packages niks3 without its nixos module
  imports = [inputs.niks3.nixosModules.niks3];

  sops = {
    secrets = let
      niks3Secret = {
        owner = config.services.niks3.user;

        restartUnits = ["niks3.service"];
      };

      # garage-setup imports the key; niks3 requires it and restarts with it
      s3Secret = {
        owner = config.services.niks3.user;

        restartUnits = ["garage-setup.service"];
      };
    in {
      # keep-sorted start
      "services/niks3/auth/api-token" = niks3Secret;
      "services/niks3/cache/signing-keypair" = niks3Secret;
      # keep-sorted end

      # printf 'access-key-id: GK%s\nsecret-access-key: %s\n' $(, openssl rand -hex 12) $(, openssl rand -hex 32)
      "services/niks3/storage/s3/access-key-id" = s3Secret;
      "services/niks3/storage/s3/secret-access-key" = s3Secret;
    };
  };

  services = let
    apiHost = "niks3.${config.networking.domain}";

    s3Host = "garage.${config.networking.fqdn}";
  in {
    traefik.dynamicConfigOptions.http = {
      routers = {
        niks3 = {
          entryPoints = ["https"];
          rule = "Host(`${apiHost}`)";

          service = "niks3";
        };

        # clients upload straight to the bucket with the urls niks3 signs
        garage = {
          entryPoints = ["https"];
          rule = "Host(`${s3Host}`)";

          service = "garage";
        };
      };

      services = {
        niks3.loadBalancer.servers = [{url = "http://${config.services.niks3.httpAddr}";}];

        garage.loadBalancer.servers = [{url = "http://${config.services.garage.settings.s3_api.api_bind_addr}";}];
      };
    };

    postgresql = {
      authRules = ["local niks3 niks3 peer"];

      ensureDatabases = ["niks3"];

      ensureUsers = [
        {
          name = "niks3";

          ensureDBOwnership = true;
        }
      ];
    };

    niks3 = {
      enable = true;

      package = pkgs.unstablePkgs.niks3;
      serverPackage = pkgs.unstablePkgs.niks3;

      serverUrl = "https://${apiHost}";

      cacheUrl = "https://nix-cache.${config.networking.domain}";

      gc.olderThan = "336h"; # 14d

      signKeyFiles = [config.sops.secrets."services/niks3/cache/signing-keypair".path];

      # to generate api-token:
      #
      # api_token="$(openssl rand -hex 32)"
      #
      # printf '%s\n' "$api_token"
      apiTokenFile = config.sops.secrets."services/niks3/auth/api-token".path;

      oidc.providers.github = {
        issuer = "https://token.actions.githubusercontent.com";

        audience = "https://niks3.${config.networking.domain}";

        rules = [
          {
            boundSubject = [
              # keep-sorted start
              "repo:hilorioze@107206970/cstrike-mod@1128394709:ref:refs/heads/main"
              "repo:hilorioze@107206970/hilot@1388112599:ref:refs/heads/main"
              "repo:hilorioze@107206970/internet-tile@1491989165:ref:refs/heads/main"
              "repo:hilorioze@107206970/mud@1434581637:ref:refs/heads/main"
              "repo:hilorioze@107206970/nixos-dotfiles@1247733377:ref:refs/heads/main"
              # keep-sorted end
            ];

            scopes = ["write"];
          }

          # let main substitute the builds of pull requests it merges; forks get no oidc token
          {
            boundSubject = [
              # keep-sorted start
              "repo:hilorioze@107206970/cstrike-mod@1128394709:pull_request"
              "repo:hilorioze@107206970/hilot@1388112599:pull_request"
              "repo:hilorioze@107206970/internet-tile@1491989165:pull_request"
              "repo:hilorioze@107206970/mud@1434581637:pull_request"
              "repo:hilorioze@107206970/nixos-dotfiles@1247733377:pull_request"
              # keep-sorted end
            ];

            boundClaims = {
              base_ref = ["main"];

              actor = [
                # keep-sorted start
                "dependabot[bot]"
                "hilorioze"
                "renovate[bot]"
                # keep-sorted end
              ];
            };

            scopes = ["write"];
          }
        ];
      };

      database = {
        # force pgx to use the postgresql service socket dir instead of its default host discovery
        connectionString = "postgresql:///niks3?host=/run/${config.systemd.services.postgresql.serviceConfig.RuntimeDirectory}";

        createLocally = false;
      };

      s3 = {
        endpoint = config.services.garage.settings.s3_api.api_bind_addr;
        useSSL = false;
        publicUrl = "https://${s3Host}";
        region = config.services.garage.settings.s3_api.s3_region;

        bucket = "nix-cache";

        accessKeyFile = config.sops.secrets."services/niks3/storage/s3/access-key-id".path;
        secretKeyFile = config.sops.secrets."services/niks3/storage/s3/secret-access-key".path;
      };
    };
  };

  systemd.services = {
    garage-setup.script = lib.mkAfter ''
      access_key_id=$(<${config.sops.secrets."services/niks3/storage/s3/access-key-id".path})
      secret_access_key=$(<${config.sops.secrets."services/niks3/storage/s3/secret-access-key".path})

      garage bucket info nix-cache >/dev/null 2>&1 || garage bucket create nix-cache
      garage key info $access_key_id >/dev/null 2>&1 || garage key import --yes -n niks3 $access_key_id $secret_access_key
      garage bucket allow --read --write --owner nix-cache --key $access_key_id

      garage bucket website --allow nix-cache # lets anyone read the bucket through `s3_web`
    '';

    niks3 = {
      after = [
        # keep-sorted start
        "garage-setup.service"
        "postgresql.target"
        "sops-nix.service"
        # keep-sorted end
      ];

      wants = ["sops-nix.service"];
      requires = [
        # keep-sorted start
        "garage-setup.service"
        "postgresql.target"
        # keep-sorted end
      ];

      # keep paths signed by the other substituters out of the cache, nix substitutes them from there; niks3 skips its own key
      environment.NIKS3_UPSTREAM_CACHE_KEY_NAMES = toString (map (key: builtins.head (lib.splitString ":" key)) (
        config.nix.settings.trusted-public-keys
        ++ config.nix.settings.extra-trusted-public-keys
      ));
    };
  };
}
