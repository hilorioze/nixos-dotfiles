{
  # keep-sorted start
  config,
  lib,
  # keep-sorted end
  ...
}: {
  sops.secrets = {
    # keep-sorted start numeric=yes
    "apps/thunderbird/accounts/mailbox-1/domain" = {};
    "apps/thunderbird/accounts/mailbox-1/local-part" = {};
    "apps/thunderbird/accounts/mailbox-2/domain" = {};
    "apps/thunderbird/accounts/mailbox-2/local-part" = {};
    "apps/thunderbird/accounts/mailbox-3/domain" = {};
    "apps/thunderbird/accounts/mailbox-3/local-part" = {};
    "apps/thunderbird/accounts/mailbox-3/real-name" = {};
    "apps/thunderbird/accounts/mailbox-4/domain" = {};
    "apps/thunderbird/accounts/mailbox-4/local-part" = {};
    "apps/thunderbird/accounts/mailbox-4/real-name" = {};
    # keep-sorted end
  };

  accounts.email.accounts = let
    # join the parts around a literal `@` because home-manager types `address` with `strMatching ".*@.*"`; sops fills them in only in thunderbird's `user.js`
    mkMailboxAddress = name: "${config.sops.placeholder."apps/thunderbird/accounts/${name}/local-part"}@${config.sops.placeholder."apps/thunderbird/accounts/${name}/domain"}";
  in {
    "hilorioze@hilorioze.com" = rec {
      primary = true;

      address = "hilorioze@hilorioze.com"; # email address used in `From:` header (`mail.identity.id_*.useremail`)
      realName = "hilorioze"; # display name shown alongside `address` in `From:` header

      imap = {
        host = "imap.hilorioze.com";
        port = 993; # `imaps`; required: home-manager default is `143` (`imap`)

        authentication = "xoauth2";
      };

      smtp = {
        host = "smtp.hilorioze.com";
        port = 465; # `smtps`; required: home-manager default is `587` (`smtp`)

        authentication = "xoauth2";
      };

      gpg = {
        key = "96715EFAA4FB67F96D3B335258DA93FDD2D02B8D";

        signByDefault = true;
      };

      userName = address; # login credential passed to imap/smtp servers (`mail.server.server_*.userName`); distinct from `address`
      # `passwordCommand` is useless here because thunderbird uses its own internal password store

      thunderbird = {
        enable = true;

        settings = id: {
          # move junk the adaptive filter finds into `Junk` before the new mail notification; the move trains rspamd
          "mail.server.server_${id}.moveOnSpam" = true;

          "mail.server.server_${id}.useServerFilter" = true; # trust rspamd's `X-Spam-Flag`
        };
      };
    };

    "hilorioze@gmail.com" = {
      address = "hilorioze@gmail.com"; # email address used in `From:` header (`mail.identity.id_*.useremail`)
      realName = "hilorioze"; # display name shown alongside `address` in `From:` header

      flavor = "gmail.com";

      gpg = config.accounts.email.accounts."hilorioze@hilorioze.com".gpg;

      thunderbird.enable = true;
    };

    "mailbox-1" = {
      address = mkMailboxAddress "mailbox-1";
      realName = "";

      flavor = "gmail.com";

      thunderbird.enable = true;
    };

    "mailbox-2" = rec {
      address = mkMailboxAddress "mailbox-2";
      realName = "";

      flavor = "outlook.office365.com-ews"; # microsoft office's client gets no imap or smtp tokens (`AADSTS65002`), only ews ones

      thunderbird = {
        enable = true;

        settings = _id:
          {
            "experimental.mail.ews.overrideOAuth.enabled" = true; # gates the per-account oauth overrides
          }
          # sign in as microsoft office, which every tenant has preapproved; the tenant requires admin approval for thunderbird's own client
          // lib.mapAttrs' (name: lib.nameValuePair "mail.ews.server.details.${config.accounts.email.accounts."mailbox-2".ews.host}.${address}.${name}") {
            useCustomDetails = true;

            applicationId = "d3590ed6-52b3-4102-aeff-aad2292ab01c";
            oauthScopes = "https://outlook.office365.com/EWS.AccessAsUser.All offline_access";

            redirectUri = "https://login.microsoftonline.com/common/oauth2/nativeclient";
            useExternalBrowser = false; # only thunderbird's own window catches the `nativeclient` redirect; office's client takes no loopback one

            usePKCE = true;
          };
      };
    };

    "mailbox-3" = {
      address = mkMailboxAddress "mailbox-3";
      realName = config.sops.placeholder."apps/thunderbird/accounts/mailbox-3/real-name";

      flavor = "gmail.com";

      thunderbird.enable = true;
    };

    "mailbox-4" = {
      address = mkMailboxAddress "mailbox-4";
      realName = config.sops.placeholder."apps/thunderbird/accounts/mailbox-4/real-name";

      flavor = "gmail.com";

      thunderbird.enable = true;
    };
  };

  # empty the `git send-email` identities home-manager derives from every account; git config is a store file where the sops placeholders never resolve
  programs.git.iniContent = lib.genAttrs [
    # keep-sorted start numeric=yes
    "sendemail.mailbox-1"
    "sendemail.mailbox-3"
    "sendemail.mailbox-4"
    # keep-sorted end
  ] (_: lib.mkForce {});
}
