{
  # nvidia powers the soldered gpu off without `pci_ignore_hotplug`, so on resume pciehp takes its link coming back for a removal and deadlocks with the driver; keep pciehp off the gpu's port
  services.udev.extraRules = ''
    ACTION=="add|bind", SUBSYSTEM=="pci_express", KERNEL=="0000:00:01.0:pcie004", DRIVER=="pciehp", ATTR{driver/unbind}="%k"
  '';
}
