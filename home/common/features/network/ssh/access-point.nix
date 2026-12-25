{
  # keep-sorted start
  config,
  pkgs,
  # keep-sorted end
  ...
}: {
  sops.secrets."credentials/ssh/router/private-key" = {};

  programs.ssh.settings."access-point" = {
    HostName = "192.168.1.252";

    User = "root";

    IdentityFile = config.sops.secrets."credentials/ssh/router/private-key".path;

    # its dropbear is from 2012 and hangs up on the default lists
    HostKeyAlgorithms = "ssh-rsa";
    KexAlgorithms = "diffie-hellman-group14-sha1";
    PubkeyAcceptedAlgorithms = "ssh-rsa";

    UserKnownHostsFile = "${pkgs.writeText "access-point-known-hosts" "192.168.1.252 ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAAAgwCKNztXC8qoYrHVjgPLnwbsjykLwinNKvPval9fogouLow3pViXqSWItKXIKcLyh/DOjDnwbvnPF5o64IrvwU2tFcHWKWRjxH85OU86oKxWVWcEEy7DwnHzWW0IkPnqhOBrMBnAjxvTfQWD7tADibYTHzL3LX/eYQ50RjHx/p62sxRr"}";

    WarnWeakCrypto = "no-pq-kex"; # its dropbear has no post-quantum key exchange
  };
}
