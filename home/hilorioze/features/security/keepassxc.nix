{
  # keep-sorted start
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  imports = [../../../common/features/security/keepassxc.nix];

  programs.keepassxc.settings = {
    GUI = {
      ApplicationTheme = "classic";

      ShowTrayIcon = true;

      MinimizeOnClose = true;
    };

    Browser = {
      Enabled = true;

      UpdateBinaryPath = false; # home-manager manages the native messaging manifests

      AlwaysAllowAccess = true;
      AlwaysAllowUpdate = true;
      HttpAuthPermission = true;

      SearchInAllDatabases = true;

      AllowLocalhostWithPasskeys = true;
    };

    FdoSecrets = {
      Enabled = true;

      ConfirmAccessItem = false; # disable access prompts
    };

    Security = {
      # keep the database unlocked no matter what
      LockDatabaseIdle = false;
      LockDatabaseScreenLock = false;
    };
  };

  # make apps that ask for a secret at login wait for keepassxc instead of failing
  xdg.dataFile."dbus-1/services/org.freedesktop.secrets.service".text = lib.generators.toINI {} {
    "D-BUS Service" = {
      Name = "org.freedesktop.secrets";

      Exec = lib.getExe' pkgs.coreutils "false"; # required by the format, but unused with `SystemdService`
      SystemdService = "app-org.keepassxc.KeePassXC@autostart.service";
    };
  };
}
