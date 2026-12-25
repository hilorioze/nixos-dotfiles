{config, ...}: {
  users.users.agent = {
    isNormalUser = true;

    openssh.authorizedKeys.keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGR6vStC3M8U1rlkVPvjb9CjUh5JYx50mDiTMilmbiZT agent@hilorioze"];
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
