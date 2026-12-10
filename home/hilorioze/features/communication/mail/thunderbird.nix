{
  # keep-sorted start
  config,
  lib,
  outputs,
  pkgs,
  # keep-sorted end
  ...
}: let
  domain = outputs.nixosConfigurations.de0.config.networking.domain;
  providerURL = "https://idm.${domain}";

  thunderbirdOAuthProvider = pkgs.callPackage ../../../../../packages/thunderbird-oauth-provider {
    oauthProvider = {
      issuer = lib.removePrefix "https://" providerURL;

      clientId = "thunderbird";

      authorizationEndpoint = "${providerURL}/application/o/authorize/";
      tokenEndpoint = "${providerURL}/application/o/token/";

      hostnames = ["imap.${domain}" "smtp.${domain}"];

      scopes = "openid email offline_access mail";

      useExternalBrowser = true;
      redirectionEndpoint = "http://127.0.0.1";

      usePKCE = true;
    };
  };

  thunderbirdUserJs = ".thunderbird/${config.programs.thunderbird.profiles.default.name}/user.js";
in {
  # render `user.js` through sops to fill in the accounts' secret addresses
  sops.templates."apps/thunderbird/user.js" = {
    content = config.home.file.${thunderbirdUserJs}.text;

    path = "${config.home.homeDirectory}/${thunderbirdUserJs}";
  };

  programs = {
    thunderbird = {
      enable = true;

      profiles.default = {
        isDefault = true; # lol, why is it not like in firefox?: "true if profile ID is 0"

        withExternalGnupg = true; # allow thunderbird to use system gpg-agent via gpgme

        # explicit account display order instead of `accounts.email.accounts` default alphabetical order
        accountsOrder = [
          "hilorioze@hilorioze.com"
          "hilorioze@gmail.com"
          "mailbox-1"
          "mailbox-2"
          # home-manager already automatically appends "Local Folders", which thunderbird assigns `account1`
        ];

        extensions = [thunderbirdOAuthProvider];

        settings = {
          # fixes extensions being disabled right after a fresh install
          "extensions.autoDisableScopes" = 14;

          # omit `User-Agent` from outgoing messages because it might be stripped in transit and invalidate the openpgp signature
          "mailnews.headers.sendUserAgent" = false;

          # move messages marked as junk by hand into the account's `Junk`; on hilorioze.com the move trains rspamd
          "mail.spam.manualMark" = true;

          # suppress thunderbird's "Know your rights" first-run notification
          "mail.rights.override" = true;

          # thunderbird checks the default client against its unwrapped binary, so it never matches and each accepted prompt leaves a new `userapp-*.desktop`
          "mail.shell.checkDefaultClient" = false;

          # disable telemetry data submission; this also prevents the first-run privacy policy tab, making `dataSubmissionPolicyBypassNotification` unnecessary
          "datareporting.policy.dataSubmissionEnabled" = false;
        };
      };
    };

    plasma.configFile.emaildefaults.PROFILE_Default.EmailClient = "thunderbird.desktop"; # resolve plasma's `preferred://mailer` to thunderbird
  };

  home = {
    file.${thunderbirdUserJs}.enable = false; # sops writes it instead

    activation = let
      thunderbirdProfileDir = "${config.home.homeDirectory}/.thunderbird/${config.programs.thunderbird.profiles.default.name}";

      # keep the fingerprint lowercased to match thunderbird's normalized value in the openpgp acceptance database; gpg accepts it as well
      gpgPrimaryKeyFingerprint = "96715efaa4fb67f96d3b335258da93fdd2d02b8d";
    in {
      # merge the public key into thunderbird's `pubring.gpg` because it requires the public key in its rnp keyring even when signing with external gpg via gpgme; also preserve other public keys already imported there
      exportGpgPublicKeyToThunderbird = lib.hm.dag.entryAfter ["writeBoundary" "importGpgKeys"] ''
        run ${lib.getExe' pkgs.coreutils "mkdir"} --parents ${thunderbirdProfileDir}

        ${lib.getExe pkgs.gnupg} --export ${gpgPrimaryKeyFingerprint} | run ${lib.getExe' pkgs.rnp "rnpkeys"} \
          --homedir ${thunderbirdProfileDir} \
          --import-keys -
      '';

      # mark own public key as verified in thunderbird's separate openpgp acceptance database because gpg ownertrust is not imported by gpgme
      # create the acceptance schema as well, so accepting this key works for both fresh and existing profiles
      # `personal` requires secret material in rnp; this profile keeps it in external gpg, so accept the exported public key as `verified`
      acceptOwnGpgPublicKeyInThunderbird = let
        thunderbirdOpenPgpDatabase = "${thunderbirdProfileDir}/openpgp.sqlite";
      in
        lib.hm.dag.entryAfter ["writeBoundary"] ''
          run ${lib.getExe' pkgs.coreutils "mkdir"} --parents ${thunderbirdProfileDir}

          run ${lib.getExe pkgs.sqlite} -cmd '.timeout 5000' ${thunderbirdOpenPgpDatabase} \
            "BEGIN;" \
            "CREATE TABLE IF NOT EXISTS acceptance_email (fpr TEXT NOT NULL, email TEXT NOT NULL, UNIQUE(fpr, email));" \
            "CREATE TABLE IF NOT EXISTS acceptance_decision (fpr TEXT NOT NULL, decision TEXT NOT NULL, UNIQUE(fpr));" \
            "CREATE UNIQUE INDEX IF NOT EXISTS acceptance_email_i1 ON acceptance_email(fpr, email);" \
            "CREATE UNIQUE INDEX IF NOT EXISTS acceptance__decision_i1 ON acceptance_decision(fpr);" \
            "DELETE FROM acceptance_email WHERE fpr = '${gpgPrimaryKeyFingerprint}';" \
            "INSERT OR REPLACE INTO acceptance_decision (fpr, decision) VALUES ('${gpgPrimaryKeyFingerprint}', 'verified');" \
            "INSERT OR IGNORE INTO acceptance_email (fpr, email) VALUES ('${gpgPrimaryKeyFingerprint}', 'hilorioze@hilorioze.com');" \
            "INSERT OR IGNORE INTO acceptance_email (fpr, email) VALUES ('${gpgPrimaryKeyFingerprint}', 'hilorioze@gmail.com');" \
            "COMMIT;"
        '';
    };
  };

  xdg.mimeApps.defaultApplications = {
    # keep-sorted start
    "application/rss+xml" = "thunderbird.desktop";
    "message/rfc822" = "thunderbird.desktop";
    "text/calendar" = "thunderbird.desktop";
    "x-scheme-handler/feed" = "thunderbird.desktop";
    "x-scheme-handler/mailto" = "thunderbird.desktop";
    "x-scheme-handler/mid" = "thunderbird.desktop";
    "x-scheme-handler/net.thunderbird" = "thunderbird.desktop";
    "x-scheme-handler/news" = "thunderbird.desktop";
    "x-scheme-handler/nntp" = "thunderbird.desktop";
    "x-scheme-handler/snews" = "thunderbird.desktop";
    "x-scheme-handler/webcal" = "thunderbird.desktop";
    "x-scheme-handler/webcals" = "thunderbird.desktop";
    # keep-sorted end
  };
}
