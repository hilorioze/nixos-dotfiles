{
  # connection defaults ignore flag names; use their numbers
  networking.networkmanager.connectionConfig = {
    "ethernet.wake-on-lan" = 64; # `magic`
    "wifi.wake-on-wlan" = 8; # `magic`
  };
}
