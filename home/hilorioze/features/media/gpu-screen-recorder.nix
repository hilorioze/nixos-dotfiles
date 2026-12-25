{lib, ...}: {
  xdg.configFile."gpu-screen-recorder/config_ui".text = let
    mkRecordOptions = prefix: {
      "${prefix}.record_options.codec" = "hevc";
      "${prefix}.record_options.video_quality" = "very_high";

      "${prefix}.record_options.audio_track_item" = [
        "false [add_audio_track]" # system and microphone
        "false device:default_output"
        "false device:default_input"

        "false [add_audio_track]" # system only
        "false device:default_output"

        "false [add_audio_track]" # microphone only
        "false device:default_input"
      ];
    };
  in
    lib.generators.toKeyValue {
      mkKeyValue = lib.generators.mkKeyValueDefault {} " ";

      listsAsDuplicateKeys = true;
    } ({
        "main.wayland_warning_shown" = true; # shut up about x11

        "replay.turn_on_replay_automatically_mode" = "turn_on_at_system_startup";

        "replay.time" = 20 * 60; # 20m in seconds
      }
      # everything except the show/hide hotkey is unbound
      // lib.genAttrs [
        # keep-sorted start
        "record.pause_unpause_hotkey"
        "record.start_stop_hotkey"
        "record.start_stop_region_hotkey"
        "record.start_stop_window_hotkey"
        "replay.save_10_min_hotkey"
        "replay.save_1_min_hotkey"
        "replay.save_hotkey"
        "replay.start_stop_hotkey"
        "screenshot.take_screenshot_hotkey"
        "screenshot.take_screenshot_region_hotkey"
        "screenshot.take_screenshot_window_hotkey"
        "streaming.start_stop_hotkey"
        # keep-sorted end
      ] (_: "0 0")
      // mkRecordOptions "record"
      // mkRecordOptions "replay");
}
