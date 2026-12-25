{pkgs, ...}: {
  programs.ssh.settings."philips-tv" = {
    HostName = "n22090_linux_tk.local"; # the tv's built-in mdns name

    User = "root";

    UserKnownHostsFile = "${pkgs.writeText "philips-tv-known-hosts" "n22090_linux_tk.local ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF20wxsQQLkdZh8P+YobH9QRG4leP/5q6kuQwklZGGrZ"}";
  };
}
