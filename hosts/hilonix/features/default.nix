{inputs, ...}: {
  imports = [
    # keep-sorted start
    ../../common/features/ai/llama-cpp.nix
    ../../common/features/android/adb.nix
    ../../common/features/audio/pipewire/lowlatency.nix
    ../../common/features/audio/pipewire/pipewire.nix
    ../../common/features/desktop/appimage.nix
    ../../common/features/desktop/flatpak.nix
    ../../common/features/desktop/login/login-before-home-manager.nix
    ../../common/features/desktop/login/silent-sddm.nix
    ../../common/features/desktop/plasma/plasma-keyboard.nix
    ../../common/features/desktop/plasma/plasma.nix
    ../../common/features/desktop/wayland.nix
    ../../common/features/files/syncthing.nix
    ../../common/features/gaming/easy-anti-cheat.nix
    ../../common/features/gaming/gamemode.nix
    ../../common/features/gaming/mangohud.nix
    ../../common/features/gaming/shared-games.nix
    ../../common/features/gaming/steam.nix
    ../../common/features/hardware/bluetooth.nix
    ../../common/features/hardware/ddcutil.nix
    ../../common/features/hardware/display-watch
    ../../common/features/hardware/dmidecode.nix
    ../../common/features/hardware/nvidia-uvm.nix
    ../../common/features/hardware/pciutils.nix
    ../../common/features/hardware/uinput.nix
    ../../common/features/hardware/usbutils.nix
    ../../common/features/media/gpu-screen-recorder.nix
    ../../common/features/network/arp-scan.nix
    ../../common/features/network/avahi.nix
    ../../common/features/network/cloudflare-ddns.nix
    ../../common/features/network/discovery-replies.nix
    ../../common/features/network/iw.nix
    ../../common/features/network/kdeconnect.nix
    ../../common/features/network/netcat.nix
    ../../common/features/network/networkmanager.nix
    ../../common/features/network/openssh.nix
    ../../common/features/network/tailscale/client.nix
    ../../common/features/network/tailscale/tailscale.nix
    ../../common/features/network/wake-on-demand
    ../../common/features/network/wol.nix
    ../../common/features/nix/home-manager.nix
    ../../common/features/nix/idle-builds.nix
    ../../common/features/nix/nix-monitored.nix
    ../../common/features/nix/nix.nix
    ../../common/features/security/audit.nix
    ../../common/features/security/pcscd.nix
    ../../common/features/security/rtkit.nix
    ../../common/features/security/tpm2.nix # required by age-plugin-tpm
    ../../common/features/security/yubikey-touch-detector.nix
    ../../common/features/services/monitoring/fluent-bit.nix
    ../../common/features/storage/kdiskmark.nix
    ../../common/features/storage/partition-manager.nix
    ../../common/features/storage/restic/home.nix
    ../../common/features/storage/smartd.nix
    ../../common/features/storage/ventoy.nix
    ../../common/features/system/boot/async-module-probing.nix
    ../../common/features/system/boot/hidden-boot-menu.nix
    ../../common/features/system/boot/initrd-without-usb-trigger.nix
    ../../common/features/system/boot/memtest86.nix
    ../../common/features/system/boot/mount-rate-limit.nix
    ../../common/features/system/boot/secure-boot.nix
    ../../common/features/system/boot/systemd-boot.nix
    ../../common/features/system/boot/ublue-kernel.nix
    ../../common/features/system/fwupd.nix
    ../../common/features/system/hardlockup-panic.nix
    ../../common/features/system/locale/i18n.nix
    ../../common/features/system/locale/time.nix
    ../../common/features/system/nix-ld.nix # the service of easy anti-cheat is an unpatched binary that updates itself
    ../../common/features/system/reclaim-protection.nix
    ../../common/features/system/reisub.nix
    ../../common/features/system/steamos-sysctls.nix
    ../../common/features/system/zswap.nix
    ../../common/features/virtualisation/libvirtd.nix
    ../../common/features/virtualisation/podman.nix
    # keep-sorted end

    (inputs.import-tree.filterNot (path: path == "/default.nix") ./.) # this file is left out so it doesn't import itself
  ];
}
