{config, ...}: {
  sops.secrets."credentials/loki/password".restartUnits = ["fluent-bit.service"];

  services.fluent-bit = {
    enable = true;

    settings = {
      env.LOKI_PASSWORD = "file:///run/credentials/fluent-bit.service/loki-password"; # not `${CREDENTIALS_DIRECTORY}`: fluent-bit doesn't expand variables in `env`

      service = {
        "storage.path" = "\${STATE_DIRECTORY}/buffer";

        "scheduler.cap" = 60; # the default backoff grows to 33 min between retries; send buffered logs within a minute after an outage
      };

      pipeline = {
        inputs = [
          {
            name = "systemd";

            tag = "systemd"; # a tag per unit splits each flush into separate loki requests; `SYSTEMD_UNIT` is already a label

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

            host = "loki.${config.networking.domain}";
            port = 443;

            tls = "on";
            "net.max_worker_connections" = 4; # reconnecting for every buffered chunk at once keeps traefik busy with tls handshakes

            http_user = config.networking.hostName;
            http_passwd = "\${LOKI_PASSWORD}";

            labels = "job=fluent-bit,host=${config.networking.hostName}";
            label_keys = "$SYSTEMD_UNIT,$SYSLOG_IDENTIFIER,$PRIORITY";

            retry_limit = "no_limits"; # the default drops a chunk after one failed retry
            "storage.total_limit_size" = "1G"; # a long loki outage drops the oldest chunks instead of filling the disk
          }
        ];
      };
    };
  };

  systemd.services.fluent-bit.serviceConfig = {
    StateDirectory = "fluent-bit";

    LoadCredential = ["loki-password:${config.sops.secrets."credentials/loki/password".path}"];

    LimitNOFILE = 65536; # a full buffer is thousands of chunk files; at the default 1024 it spins on opening the rest

    LogRateLimitBurst = 20; # every failed retry is logged; a loki outage would push everything else out of the journal
    LogRateLimitIntervalSec = "10min";
  };
}
