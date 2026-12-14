{
  imports = [
    # keep-sorted start
    ../../common/features/nix/comma.nix
    ../../common/features/nix/nix-index.nix
    # keep-sorted end

    # keep-sorted start
    ./network/ssh.nix
    ./shell/aliases.nix
    ./shell/fastfetch.nix
    ./shell/jq.nix
    ./shell/python.nix
    ./shell/ripgrep.nix
    ./shell/yq.nix
    ./shell/zsh
    # keep-sorted end
  ];
}
