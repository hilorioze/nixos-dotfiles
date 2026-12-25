{config, ...}: {
  services = {
    avahi = {
      enable = true;

      nssmdns4 = config.services.avahi.settings.server.use-ipv4;
      # leave `nssmdns6` disabled: glibc probes ipv6 first, and mdns returns NOTFOUND for ipv4-only `.local` names before the ipv4 fallback runs
      # nssmdns6 = config.services.avahi.settings.server.use-ipv6;

      settings.publish = {
        disable-publishing = false;

        publish-addresses = true;
        publish-workstation = true;
        publish-domain = true;
      };
    };

    # resolved answers mdns by default too: its address ptr records point at the plain hostname, avahi sees them as a conflict and renames the host every ~20s, flooding the lan with probes
    resolved.settings.Resolve.MulticastDNS = "resolve";
  };
}
