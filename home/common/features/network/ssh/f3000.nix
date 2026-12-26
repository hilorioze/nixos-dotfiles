{pkgs, ...}: {
  programs.ssh.settings."f3000" = {
    HostName = "192.168.1.252";
    Port = 2222; # the stock ssh server on 22 takes only rsa keys, so our own dropbear runs next to it

    User = "root";

    UserKnownHostsFile = "${pkgs.writeText "f3000-known-hosts" "[192.168.1.252]:2222 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDrqgbiySYeyGvu1+yF7JlIk31OGk5B86WCh7gV+ZjrO"}";
  };
}
