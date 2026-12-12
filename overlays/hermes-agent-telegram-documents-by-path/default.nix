_final: prev: {
  hermesAgentPatches = (prev.hermesAgentPatches or []) ++ [./telegram-documents-by-path.patch];
}
