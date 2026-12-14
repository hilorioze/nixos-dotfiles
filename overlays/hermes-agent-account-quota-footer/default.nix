_final: prev: {
  hermesAgentPatches = (prev.hermesAgentPatches or []) ++ [./account-quota-footer.patch];
}
