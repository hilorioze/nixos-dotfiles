{
  imports = [
    # keep-sorted start
    ./network/ethtool.nix
    ./network/iperf3.nix
    ./network/nftables.nix
    ./network/nmap.nix
    ./network/tcpdump.nix
    ./network/whois.nix
    ./nix/gc.nix
    ./security/polkit.nix
    ./security/sudo.nix
    ./shell/bc.nix
    ./shell/dnsutils.nix
    ./shell/file.nix
    ./shell/jq.nix
    ./shell/openssl.nix
    ./shell/python.nix
    ./shell/ripgrep.nix
    ./shell/sqlite.nix
    ./shell/tree.nix
    ./shell/xxd.nix
    ./shell/zsh.nix
    ./system/boot/tmp.nix
    ./system/coredump.nix
    ./system/dbus-activation.nix
    ./system/htop.nix
    ./system/journald.nix
    ./system/lsof.nix
    ./system/psmisc.nix
    ./system/reboot-on-panic.nix
    # keep-sorted end
  ];
}
