{
  services.pipewire = {
    enable = true;

    pulse.enable = true;

    alsa = {
      enable = true;

      support32Bit = true;
    };

    # wireplumber keys saved stream volume and mute by `media.role` before the app, and sdl and openal soft tag every stream `Game`, so muting one app mutes the others; key them by the app
    wireplumber.extraConfig."51-stream-restore-per-app"."stream.rules" = [
      {
        matches = [
          {
            "media.role" = "Game";
            "node.always-process" = true; # openal soft streams, which name neither the app nor the stream, only the node after the process
          }
        ];

        actions.update-props = {
          "media.role" = null;
          "media.name" = null;
        };
      }

      {
        matches = [{"media.role" = "Game";}];

        actions.update-props."media.role" = null;
      }
    ];
  };
}
