{
  # keep-sorted start
  lib,
  outputs,
  # keep-sorted end
  ...
}: {
  home.file.".ssh/known_hosts" = {
    force = true;

    text = ''
      github.com,gist.github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl

      ${lib.concatMapStringsSep "\n" (name: "${outputs.nixosConfigurations.${name}.config.networking.fqdn} ${lib.trim (builtins.readFile ../../../../hosts/${name}/ssh_host_ed25519_key.pub)}") (lib.attrNames outputs.deploy.nodes)}
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: machine: "${name}.${outputs.nixosConfigurations.se0.config.virtualisation.agentbox.domain} ${machine.sshHostKey}") outputs.nixosConfigurations.se0.config.virtualisation.agentbox.machines)}

      cex.hilorioze.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJFgvannOBsGfTS9JC3hTXRDOmZ47kp6WLfTm6puN/IB
      fakesynology.hilorioze.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIL48Td3OYp1cNPORvthU7HCERDli4Zfhsuh2NvnvSB8H

      node0.rayttage.net ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHXciAYeEmJZU2PwXBXamfoa/BGDJhry9elTZWOaEsNl
    '';
  };

  programs.ssh.settings = let
    mkSynologyHost = name: {"${name}.hilorioze.com".User = name;};
  in
    lib.mkMerge [
      {
        "*" = {
          HostKeyAlgorithms = "ssh-ed25519";

          ServerAliveInterval = 25; # keep nat entries alive during inactivity
        };
      }

      {
        # let vscode's sync push over its pull's connection, so the fido2 key asks for one touch; a minute also outlasts pull's rebase re-signing commits with a pin and touch each
        "github.com" = {
          ControlMaster = "auto";
          ControlPersist = "1m";
          ControlPath = "\${XDG_RUNTIME_DIR}/ssh-github-%C";
        };
      }

      # keep-sorted start
      (mkSynologyHost "cex")
      (mkSynologyHost "fakesynology")
      # keep-sorted end
    ];
}
