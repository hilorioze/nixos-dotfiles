_final: prev: {
  kdePackages = prev.kdePackages.overrideScope (_kdeFinal: kdePrev: {
    plasma-workspace = kdePrev.plasma-workspace.overrideAttrs (oldAttrs: {
      patches =
        (oldAttrs.patches or [])
        ++ [./ungrouped-task-reordering.patch];
    });
  });
}
