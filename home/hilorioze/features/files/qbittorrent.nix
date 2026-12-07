{pkgs, ...}: {
  home.packages = [pkgs.qbittorrent];

  xdg.mimeApps.defaultApplications = {
    # keep-sorted start
    "application/x-bittorrent" = "org.qbittorrent.qBittorrent.desktop";
    "x-scheme-handler/magnet" = "org.qbittorrent.qBittorrent.desktop";
    # keep-sorted end
  };
}
