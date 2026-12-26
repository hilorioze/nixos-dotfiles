{pkgs, ...}: {
  programs.ssh.settings."f5696" = {
    HostName = "192.168.1.254";
    Port = 9090; # the stock ssh server on 22 takes only rsa keys, so our own dropbear runs next to it; 9090 is already open to the lan for the firmware's unused `DataCollector`

    User = "root";

    UserKnownHostsFile = "${pkgs.writeText "f5696-known-hosts" "[192.168.1.254]:9090 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILTlOWoqCQjg3RaGqwoEcagrx4A19Il9BKEhhYzVG+CP"}";
  };
}
