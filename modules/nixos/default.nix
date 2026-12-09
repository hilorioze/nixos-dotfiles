{
  # keep-sorted start
  _3proxy = import ./3proxy.nix;
  agentbox = import ./agentbox.nix;
  postgresql = import ./postgresql.nix;
  rabbitmq = import ./rabbitmq.nix;
  sleep-proxy = import ./sleep-proxy.nix;
  tailnet = import ./tailnet.nix;
  wake-on-demand = import ./wake-on-demand.nix;
  # keep-sorted end
}
