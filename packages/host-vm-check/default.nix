{
  # keep-sorted start
  gh,
  git,
  jq,
  openssh,
  skopeo,
  writeShellApplication,
  # keep-sorted end
}:
(writeShellApplication {
  name = "host-vm-check";

  runtimeInputs = [
    # keep-sorted start
    gh
    git
    jq
    openssh
    skopeo
    # keep-sorted end
  ];

  excludeShellChecks = (import ../../shared.nix).ignoredShellcheckRules;

  text = builtins.readFile ./host-vm-check.sh;
}).overrideAttrs (oldAttrs: {
  passthru.skipUpdate = true; # the script lives in this repository

  meta = oldAttrs.meta // {description = "NixOS host configuration booted in a VM and switched to from the revision the host runs";};
})
