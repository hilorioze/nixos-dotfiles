{
  # keep-sorted start
  _3proxy = import ./3proxy.nix;
  agentbox = import ./agentbox.nix;
  deploy-guard = import ./deploy-guard.nix;
  llama-cpp = import ./llama-cpp.nix;
  postgresql = import ./postgresql.nix;
  rabbitmq = import ./rabbitmq.nix;
  restic = import ./restic.nix;
  sleep-proxy = import ./sleep-proxy.nix;
  tailnet = import ./tailnet.nix;
  upnp = import ./upnp.nix;
  wake-on-demand = import ./wake-on-demand.nix;
  # keep-sorted end
}
