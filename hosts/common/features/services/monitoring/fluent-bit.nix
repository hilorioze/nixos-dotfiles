{
  # keep-sorted start
  config,
  outputs,
  # keep-sorted end
  ...
}: {
  services.fluent-bit = {
    enable = true;

    settings = {
      service = {
        "storage.path" = "\${STATE_DIRECTORY}/buffer";

        "scheduler.cap" = 60; # the default backoff grows to 33 min between retries; send buffered logs within a minute after an outage
      };

      pipeline = {
        inputs = [
          {
            name = "systemd";

            tag = "systemd.*";

            db = "\${STATE_DIRECTORY}/journal.db"; # resume from the last entry read after a restart
            read_from_tail = true; # only on the first start, before `db` holds a cursor

            "storage.type" = "filesystem"; # buffer on disk while loki is unreachable

            strip_underscores = true; # `_SYSTEMD_UNIT` -> `SYSTEMD_UNIT`
          }
        ];

        outputs = [
          {
            name = "loki";

            match = "*";

            host = outputs.nixosConfigurations.de0.config.networking.fqdn;
            port = outputs.nixosConfigurations.de0.config.services.loki.configuration.server.http_listen_port;

            labels = "job=fluent-bit,host=${config.networking.hostName}";
            label_keys = "$SYSTEMD_UNIT,$SYSLOG_IDENTIFIER,$PRIORITY";

            retry_limit = "no_limits"; # the default drops a chunk after one failed retry
            "storage.total_limit_size" = "1G"; # a long loki outage drops the oldest chunks instead of filling the disk
          }
        ];
      };
    };
  };

  systemd.services.fluent-bit.serviceConfig.StateDirectory = "fluent-bit";
}
