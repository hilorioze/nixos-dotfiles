lib: src:
lib.composeManyExtensions [
  (final: _prev: {
    hermes-agent-source = final.applyPatches {
      name = "hermes-agent-source";

      inherit src;

      patches = final.hermesAgentPatches;
    };
  })

  # keep-sorted start
  (import ../hermes-agent-account-quota-footer)
  (import ../hermes-agent-cron-agent-reasoning-effort)
  (import ../hermes-agent-cron-monitor-url-in-terminal)
  (import ../hermes-agent-cron-scripts-in-terminal)
  (import ../hermes-agent-image-cache-model-path)
  (import ../hermes-agent-mid-turn-model-usage)
  (import ../hermes-agent-model-picker-order)
  (import ../hermes-agent-model-switch-configured-key)
  (import ../hermes-agent-openai-native-web-search-chat)
  (import ../hermes-agent-read-media)
  (import ../hermes-agent-remote-media-unknown-extensions)
  (import ../hermes-agent-skip-home-channel-restart-notices)
  (import ../hermes-agent-steer-attachments-by-path)
  (import ../hermes-agent-telegram-documents-by-path)
  (import ../hermes-agent-telegram-inline-answers)
  # keep-sorted end
]
