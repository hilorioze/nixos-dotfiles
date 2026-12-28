_final: prev: {
  unstablePkgs = prev.unstablePkgs.extend (unstableFinal: unstablePrev: {
    # nixpkgs hands claude alsa-lib through `LD_LIBRARY_PATH` for the voice mode module, and every child inherits it:
    # a program built against an older glibc that links alsa (`ffmpeg`) then fails to start
    # `DT_RPATH` on claude itself covers libraries of modules it loads, `DT_RUNPATH` doesn't
    claude-code = unstablePrev.claude-code.overrideAttrs (oldAttrs: {
      installPhase = builtins.replaceStrings ["--prefix LD_LIBRARY_PATH : ${unstableFinal.lib.makeLibraryPath [unstableFinal.alsa-lib]} \\\n"] [""] oldAttrs.installPhase;

      postFixup =
        (oldAttrs.postFixup or "")
        + ''
          ${unstableFinal.lib.getExe unstableFinal.patchelf} --force-rpath --add-rpath ${unstableFinal.lib.makeLibraryPath [unstableFinal.alsa-lib]} $out/bin/.claude-wrapped
        '';
    });
  });
}
