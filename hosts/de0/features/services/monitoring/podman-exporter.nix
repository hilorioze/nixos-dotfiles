{
  services.prometheus.exporters.podman = {
    enable = true;

    collector.enhanceMetrics = true;
  };
}
