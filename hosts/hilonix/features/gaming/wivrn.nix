{pkgs, ...}: {
  services.wivrn = {
    enable = true;

    package = pkgs.wivrn.override {cudaSupport = true;}; # nvenc encoding; needs only the driver at runtime, not the cuda toolkit

    openFirewall = true;

    autoStart = true; # the headset connecting is what wakes the computer up, so the server has to be there once it's awake

    highPriority = true;

    steam.importOXRRuntimes = true;
  };
}
