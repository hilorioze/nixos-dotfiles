_final: prev: {
  hermesAgentPatches = (prev.hermesAgentPatches or []) ++ [./skip-home-channel-restart-notices.patch];
}
