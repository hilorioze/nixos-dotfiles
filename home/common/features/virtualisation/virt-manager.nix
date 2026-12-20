{pkgs, ...}: {
  home.packages = [pkgs.virt-manager];

  dconf.settings."org/virt-manager/virt-manager/connections" = {
    uris = ["qemu:///system"];

    autoconnect = ["qemu:///system"];
  };
}
