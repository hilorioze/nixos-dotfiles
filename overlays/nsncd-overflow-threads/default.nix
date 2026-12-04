_final: prev: {
  nsncd = prev.nsncd.overrideAttrs (oldAttrs: {
    # when every worker is stuck on slow lookups, such as dns without a network, upstream queues the other requests behind them and then shuts the daemon down; serve those on extra threads
    patches =
      (oldAttrs.patches or [])
      ++ [./overflow-threads.patch];
  });
}
