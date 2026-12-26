{pkgs, ...}: {
  programs.ssh.settings."mr600" = {
    HostName = "192.168.1.253";
    Port = 2222; # the stock ssh server on 22 is locked down to the tether app and can't give a root login, so our own dropbear runs next to it

    User = "root";

    UserKnownHostsFile = "${pkgs.writeText "mr600-known-hosts" "[192.168.1.253]:2222 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOcdc77BfUbEVATIANPnfJTjxgKibj5SmZgU0B0/ZBuP"}";
  };
}
