{
  programs.plasma.configFile.kwalletrc = {
    Wallet.Enabled = false; # keep kde apps from starting kwalletd; secrets live in keepassxc

    "org.freedesktop.secrets".apiEnabled = false; # ksecretd claims `org.freedesktop.secrets` at start even with the wallet disabled; leave it to keepassxc
  };
}
