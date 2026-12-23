{
  # keep-sorted start
  config,
  pkgs,
  # keep-sorted end
  ...
}: {
  sops.secrets."credentials/ssh/router/private-key" = {};

  programs.ssh.settings."router" = {
    HostName = "192.168.1.254";

    User = "root";

    IdentityFile = config.sops.secrets."credentials/ssh/router/private-key".path;

    HostKeyAlgorithms = "rsa-sha2-256"; # its dropbear is built with rsa only
    UserKnownHostsFile = "${pkgs.writeText "router-known-hosts" "192.168.1.254 ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDOh1ce77G8hued5A1uCG4bXl1XEecAe39Bd2anFWJ/yNGdn/HGxyjt8NttsCm6yEFIY5Z3vH7KT7hbb3u8uL6+An4xkdSym1kebt+ghLvsbKTrvuWW0d/euldguZWYwpNQOV4yv+jYFn5O4yic/Nv6xzUrntlY+1/iz50tciZ6meYrJzglxpIDyG21SkpnWOwBONGfj3n/YHiF9CxZfJ7qYX3+K0rsma3mdNHEl73DF114cUp36qdiph6lAgrBcNINgoTc85ZziaylSymj9bo4z66r+bB2WJ9IrlvAfFqRB6rIyDJ6nXHgcHhQhGoM+89nfv5oV9bjavgpjwGeXx99"}";

    WarnWeakCrypto = "no-pq-kex"; # its dropbear has no post-quantum key exchange
  };
}
