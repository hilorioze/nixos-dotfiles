{
  # keep-sorted start
  _3proxy = import ./3proxy.nix;
  agentbox = import ./agentbox.nix;
  postgresql = import ./postgresql.nix;
  rabbitmq = import ./rabbitmq.nix;
  tailnet = import ./tailnet.nix;
  # keep-sorted end
}
