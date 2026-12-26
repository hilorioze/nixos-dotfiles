{inputs, ...}: {
  imports = [
    # keep-sorted start
    ../../../../common/features/desktop/fonts/corefonts.nix
    ../../../../common/features/desktop/fonts/meslo-nerd-font.nix
    ../../../../common/features/desktop/fonts/vista-fonts.nix
    ../../../../common/features/desktop/plasma/baloo.nix
    ../../../../common/features/desktop/plasma/browserintegrationreminder.nix
    ../../../../common/features/desktop/plasma/donationmessage.nix
    ../../../../common/features/desktop/plasma/kactivitymanagerd.nix
    ../../../../common/features/desktop/plasma/kdialog.nix
    ../../../../common/features/desktop/plasma/plasma.nix
    ../../../../common/features/files/7z.nix
    ../../../../common/features/files/ark.nix
    ../../../../common/features/files/dolphin.nix
    ../../../../common/features/files/rar.nix
    ../../../../common/features/gaming/mangohud.nix
    ../../../../common/features/gaming/steam.nix
    ../../../../common/features/hardware/thermalmonitor.nix
    ../../../../common/features/media/haruna.nix
    ../../../../common/features/media/spectacle.nix
    ../../../../common/features/network/kdeconnect.nix
    ../../../../common/features/network/ssh/access-point.nix
    ../../../../common/features/network/ssh/home-router.nix
    ../../../../common/features/network/ssh/mr600.nix
    ../../../../common/features/network/ssh/philips-tv.nix
    ../../../../common/features/productivity/kcalc.nix
    ../../../../common/features/productivity/onlyoffice.nix
    ../../../../common/features/security/keepassxc.nix
    ../../../../common/features/terminal/konsole.nix
    ../../../../common/features/virtualisation/virt-manager.nix
    # keep-sorted end

    # keep-sorted start
    ../../../features/ai/claude-code.nix
    ../../../features/ai/claude-desktop.nix
    ../../../features/ai/opencode-desktop.nix
    ../../../features/browsers/google-chrome.nix
    ../../../features/communication/telegram-desktop.nix
    ../../../features/desktop/stylix.nix
    ../../../features/media/gpu-screen-recorder.nix
    ../../../features/security/ssh.nix
    # keep-sorted end

    (inputs.import-tree.filterNot (path: path == "/default.nix") ./.) # this file is left out so it doesn't import itself
  ];
}
