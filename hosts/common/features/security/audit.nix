{
  security = {
    audit.enable = true; # log landlock and seccomp denials to the journal

    auditd = {
      enable = true; # without a daemon the kernel holds every record for it until the queue overflows and repeats each in the kernel log

      settings.write_logs = false; # the journal already gets every record
    };
  };
}
