_final: prev: {
  hermesAgentPatches = (prev.hermesAgentPatches or []) ++ [./mid-turn-model-usage.patch];
}
