{
  # keep-sorted start
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  # let guests get dhcp and dns from libvirt's dnsmasq; not `trustedInterfaces`: guests would reach every service of the host
  networking.firewall.interfaces.virbr0 = {
    allowedTCPPorts = [53];
    allowedUDPPorts = [
      # keep-sorted start numeric=yes
      53
      67
      # keep-sorted end
    ];
  };

  virtualisation = {
    libvirtd = {
      enable = true;

      hooks.qemu."10-vm-starting" = lib.getExe (pkgs.writeShellApplication {
        name = "vm-starting";

        runtimeInputs = [pkgs.systemd];

        excludeShellChecks = (import ../../../../shared.nix).ignoredShellcheckRules;

        text = ''
          domain=$1
          operation=$2
          suboperation=$3

          userSystemctl() {
            local user=$1
            shift

            systemctl --user --machine=$user@.host "$@"
          }

          activeGraphicalUsersSystemctl() {
            loginctl list-sessions --no-legend --no-pager |
              while read session _ user _; do
                [[
                  $(loginctl show-session $session --property=Active --value) == yes &&
                  $(loginctl show-session $session --property=Class --value) == user &&
                  $(loginctl show-session $session --property=Type --value) =~ ^(wayland|x11)$
                ]] || continue

                userSystemctl $user "$@"
              done
          }

          graphicalUsersSystemctl() {
            loginctl list-users --no-legend --no-pager |
              while read _ user _; do
                userSystemctl $user --quiet is-active graphical-session.target || continue

                userSystemctl $user "$@"
              done
          }

          case $operation/$suboperation in
            prepare/begin)
              activeGraphicalUsersSystemctl start vm-starting-notification@$domain.service
              ;;

            started/begin|release/end)
              graphicalUsersSystemctl stop vm-starting-notification@$domain.service
              ;;
          esac
        '';
      });

      qemu.vhostUserPackages = [pkgs.virtiofsd];
    };

    spiceUSBRedirection.enable = true;
  };

  systemd = {
    tmpfiles.rules = [
      "d /var/lib/libvirt/images 0711 root root -"
      "h /var/lib/libvirt/images - - - - +C" # keep copy-on-write from fragmenting vm images; libvirt sets it only when building a pool

      "L+ /var/lib/libvirt/images/virtio-win.iso - - - - ${pkgs.virtio-win.src}" # drivers and guest agents for windows guests

      "L+ /var/lib/libvirt/qemu/networks/autostart/default.xml - - - - ../default.xml" # `virsh net-autostart default` creates this link so libvirt brings up the guest network at boot

      "d /var/lib/libvirt/shares 2770 root libvirtd -"
      "A+ /var/lib/libvirt/shares - - - - default:group:libvirtd:rwx" # virtiofsd writes the files of guests as root; keep them editable for the group
    ];

    user.services."vm-starting-notification@".serviceConfig = {
      ExecStart = "${lib.getExe pkgs.libnotify} --expire-time=0 --wait %I Starting";

      # notify-send only closes `--wait` notifications gracefully on SIGINT
      KillSignal = "SIGINT";
    };
  };
}
