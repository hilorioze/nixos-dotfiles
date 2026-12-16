determinate-nix: final: _prev: {
  nix = determinate-nix.packages.${final.stdenv.hostPlatform.system}.default; # not their `overlays.default`: it builds nix against these nixpkgs, where its wasmtime fails to find zstd
}
