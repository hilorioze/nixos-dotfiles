{inputs, ...}: {
  imports = [
    # keep-sorted start
    ../../common/features/desktop/dconf.nix # fixes `ca.desrt.dconf` error (https://github.com/nix-community/home-manager/blob/f384af1bec6423a0d4ba1855917ab948f64e5808/docs/manual/faq/ca-desrt-dconf.md)
    ../../common/features/network/cloudflare-ddns-home.nix # always on at home
    ../../common/features/network/cloudflare-ddns.nix
    ../../common/features/network/dhcpcd.nix
    ../../common/features/network/discovery-replies.nix # upnpc finds the router
    ../../common/features/network/netcat.nix
    ../../common/features/network/openssh.nix
    ../../common/features/network/sleep-proxy
    ../../common/features/network/systemd-resolved.nix
    ../../common/features/network/tailscale/server.nix
    ../../common/features/network/tailscale/tailscale.nix
    ../../common/features/nix/home-manager.nix
    ../../common/features/nix/nix.nix
    ../../common/features/services/3proxy.nix
    ../../common/features/services/cookie-browser
    ../../common/features/services/coredns/lan.nix
    ../../common/features/services/monitoring/fluent-bit.nix
    ../../common/features/services/monitoring/node-exporter.nix
    ../../common/features/services/restic-server
    ../../common/features/services/storage/garage/cluster.nix
    ../../common/features/services/storage/garage/garage.nix
    ../../common/features/services/web/speedtest.nix
    ../../common/features/services/web/traefik/novnc.nix
    ../../common/features/services/web/traefik/traefik.nix
    ../../common/features/storage/btrfs.nix
    ../../common/features/storage/esp.nix
    ../../common/features/storage/restic/restic.nix
    ../../common/features/system/boot/systemd-boot.nix
    ../../common/features/system/locale/time.nix
    # keep-sorted end

    (inputs.import-tree.filterNot (path: path == "/default.nix") ./.) # this file is left out so it doesn't import itself
  ];
}
