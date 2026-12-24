{
  imports = [
    # keep-sorted start
    ./network/nftables.nix
    ./nix/gc.nix
    ./security/polkit.nix
    ./security/sudo.nix
    ./shell/dnsutils.nix
    ./shell/file.nix
    ./shell/jq.nix
    ./shell/openssl.nix
    ./shell/python.nix
    ./shell/ripgrep.nix
    ./shell/sqlite.nix
    ./shell/xxd.nix
    ./shell/zsh.nix
    ./system/boot/tmp.nix
    ./system/coredump.nix
    ./system/dbus-activation.nix
    ./system/journald.nix
    # keep-sorted end
  ];
}
