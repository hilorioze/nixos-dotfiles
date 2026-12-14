final: prev: {
  syncthingtray = prev.syncthingtray.overrideAttrs (oldAttrs: {
    # qt 6.12.1 strips passwords from urls in error messages; accept both forms in the connector test
    patches =
      (oldAttrs.patches or [])
      ++ [
        (final.fetchpatch {
          url = "https://github.com/Martchus/syncthingtray/commit/2f650614eb200c196fda939785416ed6c38301a0.patch";

          hash = "sha256-AmnojjdLSRlCjXV2BXXHCYYxpLl4dvqQaFFysO04kXg=";
        })
      ];
  });
}
