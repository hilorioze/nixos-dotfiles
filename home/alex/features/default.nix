{
  imports = [
    # keep-sorted start
    ../../common/features/network/ssh
    ../../common/features/nix/comma.nix
    ../../common/features/nix/nix-index.nix
    # keep-sorted end

    ./shell/bash.nix
  ];
}
