_final: prev: {
  hermesAgentPatches = (prev.hermesAgentPatches or []) ++ [./remote-media-unknown-extensions.patch];
}
