{
  boot.initrd.systemd.services.systemd-udev-trigger.serviceConfig.ExecStart = [
    ""
    "-udevadm trigger --type=all --action=add --subsystem-nomatch=usb --prioritized-subsystem=module,block,tpmrm,net,tty,input" # reading a root hub's name waits for all its ports, and leaving the initrd waits for that; the main system triggers usb devices again
  ];
}
