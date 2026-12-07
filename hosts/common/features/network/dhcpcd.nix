{
  networking = {
    useDHCP = false; # limit `dhcpcd` to the nics facter found; with `true` it also puts link-local addresses on container veths

    dhcpcd.persistent = true; # keep addresses and routes while `dhcpcd` restarts in a switch, so tailscale, dns and the deploy connection survive it
  };
}
