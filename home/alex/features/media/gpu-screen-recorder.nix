{
  # hide the system-wide autostart item; its global hotkeys take `Print` before spectacle
  xdg.configFile."autostart/gpu-screen-recorder.desktop".text = ''
    [Desktop Entry]
    Hidden=true
  '';
}
