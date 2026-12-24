{
  # keep-sorted start
  config,
  lib,
  # keep-sorted end
  ...
}: {
  imports = [./coredns.nix];

  networking.firewall = {
    allowedTCPPorts = [53];
    allowedUDPPorts = [53];
  };

  services = {
    resolved.settings.Resolve = {
      DNSStubListener = false; # free `:53` for coredns listening globally
      DNSStubListenerExtra = "127.0.0.1:1053"; # keep available locally on a non-conflicting port
    };

    coredns.config = let
      domain = config.networking.domain;

      lanHostNames = [
        # keep-sorted start
        "cex"
        "cex-nixos"
        "fakesynology"
        "fakesynology-nixos"
        # keep-sorted end
      ];

      mkLanTarget = hostName:
        if hostName == config.networking.hostName
        then "_outbound"
        else "${hostName}.local";
    in
      lib.mkAfter ''
        . {
          # `fakesynology.${domain}` -> `fakesynology.local`
          ${lib.concatMapStringsSep "\n" (
            hostName: "rewrite stop name exact ${hostName}.${domain}. ${mkLanTarget hostName}."
          )
          lanHostNames}

          # `immich.fakesynology.${domain}` -> CNAME (public dns) `fakesynology.${domain}` -> `fakesynology.local`
          ${lib.concatMapStringsSep "\n" (
            hostName: "rewrite continue cname exact ${hostName}.${domain}. ${mkLanTarget hostName}."
          )
          lanHostNames}

          forward _outbound. ${config.services.resolved.settings.Resolve.DNSStubListenerExtra} # avoid self-resolution to irrelevant addresses
          forward local. ${config.services.resolved.settings.Resolve.DNSStubListenerExtra}

          # resolved answers with a link-local address, which clients can't reach without knowing the interface
          template IN AAAA _outbound. {
            rcode NOERROR
          }

          # resolved answers SERVFAIL after a 4s mdns timeout for hosts without ipv6
          template IN AAAA local. {
            rcode NOERROR
          }

          # keep the fire tv on its current fire os
          template ANY ANY softwareupdates.amazon.com. {
            rcode NXDOMAIN
          }

          import upstream
        }
      '';
  };

  environment.etc."resolv.conf".text = lib.mkForce ''
    nameserver 127.0.0.1
  '';
}
