_final: prev: {
  hermesAgentPatches = (prev.hermesAgentPatches or []) ++ [./model-picker-order.patch];
}
