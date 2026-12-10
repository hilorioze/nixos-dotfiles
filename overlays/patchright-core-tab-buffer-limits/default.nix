_final: prev: {
  patchright-core = prev.patchright-core.overrideAttrs (oldAttrs: {
    # an mcp tab keeps every request and console message of its page until the next navigation or snapshot, so a page polling in the background grows playwright-mcp without bound; keep the latest thousand
    patches =
      (oldAttrs.patches or [])
      ++ [./tab-buffer-limits.patch];
  });
}
