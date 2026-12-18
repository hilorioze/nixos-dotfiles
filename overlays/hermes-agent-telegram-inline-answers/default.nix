_final: prev: {
  hermesAgentPatches = (prev.hermesAgentPatches or []) ++ [./inline-answers.patch];
}
