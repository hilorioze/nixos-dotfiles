{
  # keep-sorted start
  config,
  pkgs,
  # keep-sorted end
  ...
}: {
  users.users.agent = {
    isNormalUser = true;

    openssh.authorizedKeys.keys = [
      # keep-sorted start
      "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBMc64ALZXbsXv9hW5E08eKsZ6U8EZ5SejvmK5Kzh4ibtFxlDpyoXGpRyQhW7h2mBCXRbOOA6LWyhho658OiOh+M= agent@hilonix"
      "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBNVKWA6NZtLuLHG6MW47MG6wnsgP4OMyKMJLxz86gshMnfGfRBNoLqdAV0jR0woMne+hwb3l1nhDvPUKX0oEYRg= agent@lelonix"
      # keep-sorted end
    ];

    # inspection tools for ssh sessions
    packages = with pkgs; [
      # keep-sorted start
      dmidecode
      dnsutils
      file
      jq
      openssl
      python3
      ripgrep
      sqlite
      xxd
      # keep-sorted end
    ];
  };

  services.displayManager.hiddenUsers = [config.users.users.agent.name];

  security.sudo.extraRules = [
    {
      users = [config.users.users.agent.name];

      commands = [
        {
          command = "ALL";

          options = ["NOPASSWD"];
        }
      ];
    }
  ];
}
