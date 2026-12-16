{inputs, ...}: {
  imports = [
    # keep-sorted start
    ../../common/features/desktop/plasma/plasma-keyboard.nix
    ../../common/features/desktop/plasma/plasma.nix
    ../../common/features/network/avahi.nix
    ../../common/features/nix/determinate-nix.nix
    ../../common/features/nix/nix-monitored.nix
    ../../common/features/storage/partition-manager.nix
    # keep-sorted end

    (inputs.import-tree.filterNot (path: path == "/default.nix") ./.) # this file is left out so it doesn't import itself
  ];
}
