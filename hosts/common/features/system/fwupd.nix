{
  systemd.services.fwupd.after = ["systemd-suspend.service"]; # it opens the gpus at startup, and on resume that can keep logind from giving kwin its gpu back and leave the screens black
}
