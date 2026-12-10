{pkgs, ...}: {
  environment = {
    systemPackages = [pkgs.android-tools];

    # let devices connected over the network sleep; the adb server sends tcp keepalives every 1s by default
    sessionVariables.ADB_TCP_KEEPALIVE_INTERVAL = "0";
  };
}
