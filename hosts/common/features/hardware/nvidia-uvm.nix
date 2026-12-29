{lib, ...}: {
  boot.kernelModules.nvidia_uvm = lib.mkForce false; # it loads `nvidia`, which waits until every device in the system is initialized, and startup waits for this list

  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="module", KERNEL=="nvidia", RUN{builtin}+="kmod load nvidia_uvm"
  '';
}
