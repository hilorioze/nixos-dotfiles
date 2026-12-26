{
  # keep-sorted start
  config,
  inputs,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: let
  inherit (config.networking) domain;

  authentikHost = "idm.${domain}";
  ldapHost = config.networking.fqdn;

  authentikHttpAddress = lib.head config.services.authentik.settings.listen.http;
  authentikLdapAddress = lib.head config.services.authentik.settings.listen.ldap;

  # each also needs its block in `authentik/users.yaml`
  users = [
    # keep-sorted start
    "alex"
    "caligula"
    "cat"
    "danil"
    "hilorioze"
    "zikkk"
    # keep-sorted end
  ];
  mkInitialPasswordSecret = username: "services/authentik/users/${username}/initial-password";

  # bootstrap-only throwaway hash
  bootstrapPasswordHash = "pbkdf2_sha256$1000000$VtonnTnTF8QFxmNWSgCcf2$gUd6YTti7U4tXhh9LUJ5QWCKroJe3anKm5B47dhqWLk=";

  # authentik-nix's own scope keeps its binary cache for everything but the patched python sources, which every authentik process runs from
  authentikScope = inputs.authentik-nix.legacyPackages.${pkgs.stdenv.hostPlatform.system}.authentikComponents.overrideScope (_: prev: {
    authentikComponents =
      prev.authentikComponents
      // {
        staticWorkdirDeps = prev.authentikComponents.staticWorkdirDeps.override {
          patches =
            prev.patches
            ++ [
              ./blueprint-deadlock-retry.patch # parallel applies of a deploy update the same rows of their shared dependency blueprints, and postgres aborts one of them; retry it instead of leaving it failed until the hourly discovery
              ./outpost-permissions.patch # backports goauthentik/authentik#26928, in main but not in 2026.8: every save of a provider rewrote all permissions of its outpost; drop with the release that has it
            ];
        };
      };
  });

  blueprints = pkgs.runCommand "authentik-blueprints" {} ''
    mkdir --parents $out

    cp --recursive \
      ${config.services.authentik.authentikComponents.staticWorkdirDeps}/blueprints/. \
      $out/

    install --mode 0644 ${pkgs.replaceVars ./users.yaml {inherit domain;}} $out/users.yaml

    install --mode 0644 ${./authentication.yaml} $out/authentication.yaml

    install --mode 0644 ${./ldap.yaml} $out/ldap.yaml
    # the worker's copies of the rendered sops templates: authentik reapplies a blueprint only when its file changes, so each changes with its own secret alone
    ln --symbolic /run/credentials/authentik-worker.service/ldap-outpost-blueprint $out/ldap-outpost.yaml
    ln --symbolic /run/credentials/authentik-worker.service/mail-blueprint $out/mail.yaml

    install --mode 0644 ${pkgs.replaceVars ./traefik.yaml {inherit domain;}} $out/traefik.yaml

    install --mode 0644 ${pkgs.replaceVars ./carcass.yaml {inherit domain;}} $out/carcass.yaml

    install --mode 0644 ${pkgs.replaceVars ./twitch-drops-miner.yaml {inherit domain;}} $out/twitch-drops-miner.yaml

    install --mode 0644 ${pkgs.replaceVars ./agentbox-browser.yaml {inherit domain;}} $out/agentbox-browser.yaml

    install --mode 0644 ${pkgs.replaceVars ./cookie-browser.yaml {inherit domain;}} $out/cookie-browser.yaml

    install --mode 0644 ${pkgs.replaceVars ./claude-code-gateway.yaml {inherit domain;}} $out/claude-code-gateway.yaml

    install --mode 0644 ${pkgs.replaceVars ./hilot-browser.yaml {inherit domain;}} $out/hilot-browser.yaml

    install --mode 0644 ${./embedded-outpost.yaml} $out/embedded-outpost.yaml
  '';
in {
  imports = [inputs.authentik-nix.nixosModules.default];

  sops = {
    secrets =
      {
        "services/authentik/secret-key".restartUnits = ["authentik-worker.service"]; # authentik requires the worker and restarts with it

        # keep-sorted start block=yes newline_separated=yes
        "services/authentik/ldap/outposts/mail-directory/token".restartUnits = ["authentik-ldap.service"];

        "services/authentik/ldap/users/mail-directory/password" = {};
        # keep-sorted end
      }
      // lib.genAttrs (map mkInitialPasswordSecret users) (_: {});

    templates = {
      "services/authentik/secret-key.env".content = "AUTHENTIK_SECRET_KEY=${config.sops.placeholder."services/authentik/secret-key"}";

      # keep-sorted start block=yes newline_separated=yes
      "services/authentik/blueprints/ldap-outpost.yaml" = {
        content = builtins.replaceStrings ["@token@"] [config.sops.placeholder."services/authentik/ldap/outposts/mail-directory/token"] (builtins.readFile ./ldap-outpost.yaml);

        restartUnits = ["authentik-worker.service"]; # the worker loads it as a credential at start
      };

      "services/authentik/blueprints/mail.yaml" = {
        content = builtins.replaceStrings ["@password@"] [config.sops.placeholder."services/authentik/ldap/users/mail-directory/password"] (builtins.readFile ./mail.yaml);

        restartUnits = ["authentik-worker.service"]; # the worker loads it as a credential at start
      };
      # keep-sorted end

      "services/authentik-ldap/outpost.env".content = ''
        AUTHENTIK_HOST=http://${authentikHttpAddress}

        AUTHENTIK_TOKEN=${config.sops.placeholder."services/authentik/ldap/outposts/mail-directory/token"}
      '';
    };
  };

  networking.firewall.allowedTCPPorts = [
    # keep-sorted start numeric=yes
    6636
    9443
    # keep-sorted end
  ];

  services = {
    postgresql.authRules = ["local authentik authentik peer"];

    authentik = {
      enable = true;

      inherit (authentikScope) authentikComponents;

      environmentFile = config.sops.templates."services/authentik/secret-key.env".path;

      settings = {
        blueprints_dir = "/run/authentik/rendered-blueprints"; # in the worker's runtime directory: only the worker reads blueprints, and fills this at its start

        listen = {
          http = ["127.0.0.1:9000"];
          https = []; # disable default `[::]:9443`; traefik terminates tls

          ldap = ["127.0.0.1:3389"];
          ldaps = []; # traefik terminates tls

          metrics = []; # disable unused default `[::]:9300`

          radius = []; # disable unused default `[::]:1812`
        };
      };

      worker.listenHTTP = "127.0.0.1:9001"; # use ipv4 loopback instead of default `[::1]:9001`
    };

    authentik-ldap = {
      enable = true;

      listenMetrics = ""; # disable unused default `[::1]:9302`

      environmentFile = config.sops.templates."services/authentik-ldap/outpost.env".path;
    };

    traefik = {
      dynamicConfigOptions = {
        http = {
          middlewares.oidc-login.forwardAuth.address = "http://${authentikHttpAddress}/outpost.goauthentik.io/auth/traefik"; # the embedded outpost through loopback instead of the `forward-auth` entrypoint

          routers = {
            authentik-http = {
              entryPoints = ["http"];
              rule = "Host(`${authentikHost}`)";

              middlewares = ["redirect-to-https"];

              service = "noop@internal";
            };

            authentik = {
              entryPoints = ["https"];
              rule = "Host(`${authentikHost}`)";

              service = "authentik";
            };

            authentik-forward-auth = {
              entryPoints = ["forward-auth"];
              rule = "Host(`${authentikHost}`) && Path(`/outpost.goauthentik.io/auth/traefik`)";

              service = "authentik";
            };
          };

          services.authentik.loadBalancer.servers = [{url = "http://${authentikHttpAddress}";}];
        };

        tcp = {
          routers.authentik-ldap = {
            entryPoints = ["ldaps"];
            rule = "HostSNI(`${ldapHost}`)";

            tls.certResolver = "cloudflare";

            service = "authentik-ldap";
          };

          services.authentik-ldap.loadBalancer = {
            servers = [{address = authentikLdapAddress;}];

            serversTransport = "authentik-ldap";
          };

          serversTransports.authentik-ldap.proxyProtocol = {}; # pass client addresses on, so authentik's brute-force protection sees them instead of traefik's loopback
        };
      };

      staticConfigOptions.entryPoints = {
        # keep-sorted start block=yes newline_separated=yes numeric=yes by_regex=address\s*=\s*[^;]*?:(\d+)
        ldaps.address = ":6636";

        # the other hosts' traefik asks the embedded outpost here whether a request may pass
        forward-auth = {
          address = ":9443";

          http.tls.certResolver = "cloudflare";

          forwardedHeaders.insecure = true; # the outpost picks the app by their `X-Forwarded-*` headers; spoofing them here gains nothing, since this entrypoint serves only the session check, not the login or any service
        };
        # keep-sorted end
      };
    };
  };

  systemd.services = {
    authentik-ldap.restartTriggers = [config.environment.etc."authentik/config.yml".source]; # the module restarts only the server and worker on a config change, leaving the outpost on its old listeners

    authentik-worker = {
      preStart = "cp --recursive --dereference ${blueprints} ${config.services.authentik.settings.blueprints_dir}"; # real files: authentik refuses a blueprint whose resolved path leaves `blueprints_dir`, such as a link to a credential

      environment = {
        AUTHENTIK_BOOTSTRAP_PASSWORD_HASH = bootstrapPasswordHash;

        AUTHENTIK_LISTEN__METRICS = lib.mkForce null; # inherit `listen.metrics`; the worker rejects an empty environment override
      };

      serviceConfig.LoadCredential = let
        mkInitialPasswordLoadCredential = username: "initial-password-${username}:${config.sops.secrets.${mkInitialPasswordSecret username}.path}";
      in
        map mkInitialPasswordLoadCredential users
        ++ [
          # keep-sorted start
          "ldap-outpost-blueprint:${config.sops.templates."services/authentik/blueprints/ldap-outpost.yaml".path}"
          "mail-blueprint:${config.sops.templates."services/authentik/blueprints/mail.yaml".path}"
          # keep-sorted end
        ];
    };
  };
}
