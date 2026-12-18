_final: prev: {
  hermesAgentPatches = (prev.hermesAgentPatches or []) ++ [./read-media.patch];
}
