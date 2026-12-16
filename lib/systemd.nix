{lib}: {
  # sandboxing for own services; a service lifts what it needs by setting the option itself
  hardening.serviceConfig = lib.mapAttrs (_: lib.mkDefault) {
    CapabilityBoundingSet = ""; # also rules out loading modules, setting the clock or the hostname and realtime scheduling
    NoNewPrivileges = true;

    PrivateTmp = true;
    PrivateDevices = true;
    ProtectSystem = "strict";
    ProtectHome = true;
    RestrictSUIDSGID = true;

    # a root service without capabilities still owns these files
    ProtectKernelTunables = true;
    ProtectControlGroups = true;

    ProtectProc = "invisible";

    RestrictAddressFamilies = [
      # keep-sorted start
      "AF_INET"
      "AF_INET6"
      "AF_UNIX"
      # keep-sorted end
    ];

    RestrictNamespaces = true;

    SystemCallArchitectures = "native"; # the filter covers only native calls
    SystemCallFilter = [
      # keep-sorted start
      "@pkey" # v8 protects its code with memory protection keys
      "@system-service"
      # keep-sorted end
    ];
  };
}
