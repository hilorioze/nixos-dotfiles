{
  # dbus can start these services while a switch has their sockets closed; systemd refuses to open a socket once its service is running
  systemd.services = {
    # keep-sorted start
    systemd-hostnamed.stopIfChanged = false;
    systemd-importd.stopIfChanged = false;
    systemd-machined.stopIfChanged = false;
    # keep-sorted end
  };
}
