_final: prev: {
  pythonPackagesExtensions =
    prev.pythonPackagesExtensions
    ++ [
      (python-final: python-prev: {
        pytapo = python-prev.pytapo.overridePythonAttrs (oldAttrs: {
          dependencies = oldAttrs.dependencies ++ [python-final.aiofiles]; # the downloader imports it without the package declaring it
        });
      })
    ];
}
