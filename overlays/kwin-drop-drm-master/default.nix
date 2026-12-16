final: prev: {
  kdePackages = prev.kdePackages.overrideScope (_kdeFinal: kdePrev: {
    kwin = kdePrev.kwin.overrideAttrs (oldAttrs: {
      # reopening a paused gpu can block logind from reclaiming drm master and leave all screens dark after resume
      patches =
        (oldAttrs.patches or [])
        ++ [
          (final.fetchpatch {
            url = "https://invent.kde.org/plasma/kwin/-/commit/30ccaf926c8663e789852b478fe65f0543acec75.patch";

            hash = "sha256-sBY/1AnGShn6qfV8Bzkcf+m5AVqXGL+WEDV1mxUKceA=";
          })
        ];
    });
  });
}
