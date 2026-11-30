_final: prev: {
  hermesAgentPatches = (prev.hermesAgentPatches or []) ++ [./cron-agent-reasoning-effort.patch];
}
