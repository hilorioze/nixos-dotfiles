{
  # keep-sorted start
  deploy-rs,
  git,
  openssh,
  writeShellApplication,
  # keep-sorted end
}:
(writeShellApplication {
  name = "deploy";

  runtimeInputs = [
    # keep-sorted start
    deploy-rs
    git
    openssh
    # keep-sorted end
  ];

  excludeShellChecks = (import ../../shared.nix).ignoredShellcheckRules;

  text = builtins.readFile ./deploy.sh;
}).overrideAttrs (oldAttrs: {
  passthru.skipUpdate = true; # the script lives in this repository

  meta = oldAttrs.meta // {description = "deploy-rs under a lock on the host, refusing rollouts that drop changes the host runs";};
})
