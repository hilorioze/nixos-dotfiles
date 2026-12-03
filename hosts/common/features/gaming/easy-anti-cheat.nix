{
  # anti-cheat reads them from the command line
  boot.kernelParams = [
    # keep-sorted start
    "intel_iommu=on" # required on amd too
    "iommu.passthrough=0"
    "lockdown=integrity"
    "sysctl.kernel.kexec_load_disabled=1"
    # keep-sorted end
  ];

  # the installer doesn't create them
  systemd.tmpfiles.rules = [
    # keep-sorted start
    "d /usr/lib/systemd/system 0755 root root -"
    "d /usr/local/bin 0755 root root -"
    # keep-sorted end
  ];
}
