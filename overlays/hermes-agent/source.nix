src: final: _prev: {
  hermes-agent-source = final.applyPatches {
    name = "hermes-agent-source";

    inherit src;

    patches = [
      # keep-sorted start
      ./account-quota-footer.patch
      ./cron-agent-reasoning-effort.patch
      ./cron-monitor-url-in-terminal.patch
      ./cron-scripts-in-terminal.patch
      ./idle-compaction-in-background.patch
      ./image-cache-model-path.patch # the cache file part of https://github.com/NousResearch/hermes-agent/pull/128229; drop once it lands
      ./memory-diff.patch
      ./mid-turn-model-usage.patch
      ./model-picker-order.patch
      ./model-switch-configured-key.patch
      ./openai-native-web-search-chat.patch
      ./read-media.patch
      ./remote-media-unknown-extensions.patch
      ./skip-home-channel-restart-notices.patch
      ./steer-attachments-by-path.patch
      ./telegram-documents-by-path.patch
      ./telegram-inline-answers.patch
      ./telegram-providers.patch
      ./telegram-skip-comments.patch
      # keep-sorted end
    ];

    postPatch = ''
      cp ${./byok.py} gateway/byok.py
      cp ${./telegram_providers.py} plugins/platforms/telegram/telegram_providers.py
    '';
  };
}
