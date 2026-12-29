{
  boot.kernelModules = ["binfmt_misc"]; # startup waits for it, and on demand it loads only after `nvidia` is initialized
}
