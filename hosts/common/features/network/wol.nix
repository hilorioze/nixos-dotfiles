{pkgs, ...}: {
  # connection defaults ignore flag names; use their numbers
  networking.networkmanager.connectionConfig = {
    "ethernet.wake-on-lan" = 64; # `magic`
    "wifi.wake-on-wlan" = 8; # `magic`
  };

  systemd.services.tailscaled = let
    wakeMacEnvironmentFile = "/run/tailscale/wake-mac.env";
  in {
    path = with pkgs; [
      # keep-sorted start
      iproute2
      jq
      # keep-sorted end
    ];

    # publish the physical interfaces' mac addresses to the tailnet, so its hosts know where to send magic packets
    preStart = ''
      wake_macs=$(ip --json --details link show | jq --raw-output '[.[] | select(.parentbus) | .permaddr // .address] | join(",")') # `.permaddr`: wifi can have a random address

      echo TS_WAKE_MAC=$wake_macs >${wakeMacEnvironmentFile}
    '';

    serviceConfig.EnvironmentFile = "-${wakeMacEnvironmentFile}"; # `-` lets `preStart` itself start before the file exists
  };
}
