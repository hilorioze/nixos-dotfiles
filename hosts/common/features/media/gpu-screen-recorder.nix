{
  # keep-sorted start
  config,
  pkgs,
  # keep-sorted end
  ...
}: {
  environment.systemPackages = [
    (pkgs.makeAutostartItem {
      name = "gpu-screen-recorder";

      package = config.programs.gpu-screen-recorder.ui.package;
    })
  ];

  programs.gpu-screen-recorder = {
    enable = true;

    ui.enable = true;
  };
}
