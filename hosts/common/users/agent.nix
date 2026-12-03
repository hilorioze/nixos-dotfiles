{config, ...}: {
  users.users.agent = {
    isNormalUser = true;

    openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBoZ1gmNz36Q9r6L6kYlBeW20C/3RlFECa6zZv7bORr/ agent@hilorioze"];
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
