{
  # keep-sorted start
  config,
  lib,
  # keep-sorted end
  ...
}: {
  services.haproxy = {
    enable = true;

    # `defaults` reach only the sections after them
    config = lib.mkBefore ''
      resolvers tailnet
        # haproxy reads `resolv.conf` only at start, before tailscaled writes its resolver there at boot; public dns answers with lan addresses
        nameserver tailscaled 100.100.100.100:53

      defaults
        mode tcp

        timeout connect 5s
        timeout client 1h
        timeout server 1h

        default-server check resolvers tailnet init-addr none
    '';
  };

  systemd.services.haproxy.reloadTriggers = [config.environment.etc."haproxy.cfg".source]; # the module reads the config through `/etc`, so a switch leaves the unit alone on a config change
}
