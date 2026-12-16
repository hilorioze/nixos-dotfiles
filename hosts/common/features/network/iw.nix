{pkgs, ...}: {
  # for every account, root included: a scan needs `CAP_NET_ADMIN`
  environment.systemPackages = [pkgs.iw];
}
