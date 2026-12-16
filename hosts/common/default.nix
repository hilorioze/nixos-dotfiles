{
  # keep-sorted start
  inputs,
  outputs,
  # keep-sorted end
  ...
}: {
  imports =
    [
      ./features
    ]
    ++ (builtins.attrValues outputs.nixosModules);

  nixpkgs = {
    overlays = [outputs.overlays.default];

    config.allowUnfree = true;
  };

  system.configurationRevision = inputs.self.rev or inputs.self.dirtyRev or null; # `deploy-rs-guard` compares it with the commit it rolls out, so one rollout can't drop changes another put on the host
}
