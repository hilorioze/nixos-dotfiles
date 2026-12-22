{lib, ...}: {
  nix.settings.min-free = lib.mkForce 0; # don't collect garbage during downloads; the store is in ram and can be smaller than the usual `10G` limit
}
