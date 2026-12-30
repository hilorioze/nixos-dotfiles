{
  boot.kernel.sysfs.module.module.parameters.async_probe = true; # otherwise every module waits for the probes of all others, and `nvidia` takes seconds; not a kernel parameter: the initrd relies on the probe order
}
