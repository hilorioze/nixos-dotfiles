final: prev: {
  ayugram-desktop = prev.ayugram-desktop.overrideAttrs (oldAttrs: {
    unwrapped = oldAttrs.unwrapped.overrideAttrs (unwrappedAttrs: {
      # webkitgtk aborts on missing time zone data in ayugram's bundled icu; hide the bundled symbols
      patches =
        (unwrappedAttrs.patches or [])
        ++ [
          (final.fetchpatch {
            url = "https://github.com/AyuGram/lib_icu/commit/62f9a5f47e329abdd6bbc7754b4784dfd952a688.patch";

            hash = "sha256-3B+0ypJ+SUCruj/3rRkZmX/TZFew4CznuJckfvQ1HUA=";

            stripLen = 1;
            extraPrefix = "Telegram/lib_icu/";
          })
        ];
    });
  });
}
