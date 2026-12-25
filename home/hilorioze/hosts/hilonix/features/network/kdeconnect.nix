{outputs, ...}: {
  services.kdeconnect.trustedDevices."898e8e8d37544e0abc04fe15939c427c" = {
    type = "laptop";

    name = "lelonix";

    certificate = outputs.nixosConfigurations.lelonix.config.home-manager.users.hilorioze.xdg.configFile."kdeconnect/certificate.pem".text;
  };

  xdg.configFile."kdeconnect/certificate.pem".text = ''
    -----BEGIN CERTIFICATE-----
    MIIBnjCCAUSgAwIBAgIUWGgUtzQCkqZmasaJqHb/pVC1luMwCgYIKoZIzj0EAwQw
    TzEpMCcGA1UEAwwgOTJkZjIyZTVhOGUzNDMwMjkzNDUxYmE3MWRmMzg3NTMxDDAK
    BgNVBAoMA0tERTEUMBIGA1UECwwLS0RFIENvbm5lY3QwHhcNMjUwMTI5MjAzOTUw
    WhcNMzYwMTI3MjAzOTUwWjBPMSkwJwYDVQQDDCA5MmRmMjJlNWE4ZTM0MzAyOTM0
    NTFiYTcxZGYzODc1MzEMMAoGA1UECgwDS0RFMRQwEgYDVQQLDAtLREUgQ29ubmVj
    dDBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABHvJAhTjly4mZrXWPoGkUS76E1eb
    nRMD/tqPI7pspv4kZBtZJEjnTpIpra81mGwRiPyzwawjtfDvQeJcEST6ulcwCgYI
    KoZIzj0EAwQDSAAwRQIgfGDNkb9nnPCrLVp2UcRBPD3LvibwDPhuV3Hi/fshCMEC
    IQCdAUtNSu/C9pDciNf8FOKNKp/ZjwxBkx7247obxshkvg==
    -----END CERTIFICATE-----
  '';
}
