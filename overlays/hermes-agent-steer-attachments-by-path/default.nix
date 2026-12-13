_final: prev: {
  hermesAgentPatches = (prev.hermesAgentPatches or []) ++ [./steer-attachments-by-path.patch];
}
