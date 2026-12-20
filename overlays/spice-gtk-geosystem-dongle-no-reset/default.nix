final: prev: {
  spice-gtk = prev.spice-gtk.override {
    # the geosystem gs dongle re-enumerates as a new device on every reset, so redirection fails with `LIBUSB_ERROR_NOT_FOUND`; skip its resets in the spice client only, qemu keeps the cached `usbredir`
    usbredir = final.usbredir.overrideAttrs (oldAttrs: {
      patches =
        (oldAttrs.patches or [])
        ++ [./usbredir-reset-quirk.patch];
    });
  };
}
