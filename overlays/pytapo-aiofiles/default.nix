_final: prev: {
  pythonPackagesExtensions =
    prev.pythonPackagesExtensions
    ++ [
      (pythonFinal: pythonPrev: {
        pytapo = pythonPrev.pytapo.overridePythonAttrs (oldAttrs: {
          dependencies = oldAttrs.dependencies ++ [pythonFinal.aiofiles]; # the downloader imports it without the package declaring it
        });
      })
    ];
}
