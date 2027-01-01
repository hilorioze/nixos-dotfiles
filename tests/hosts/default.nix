# boots a host's configuration in a vm next to a stand-in for the internet; with `base` a second vm boots that configuration and switches to the host's
{
  # keep-sorted start
  base ? null,
  configuration,
  githubRepositories ? {},
  hostPkgs,
  # keep-sorted end
}: let
  inherit (hostPkgs) lib;

  # owner/repository -> the commit, tree and tarball of a repository the host fetches at run time, and the store paths its build there needs; the vms reach neither github nor a binary cache
  repositories =
    lib.mapAttrs (_repository: repository:
      repository
      // {
        tarball = builtins.storePath repository.tarball;

        paths = map builtins.storePath repository.paths;
      })
    githubRepositories;

  # signs the certificates the stand-in for the internet answers with
  certificateAuthority =
    hostPkgs.runCommand "host-vm-check-ca" {
      nativeBuildInputs = [hostPkgs.openssl];
    } ''
      mkdir $out

      openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 3650 -subj /CN=host-vm-check -addext keyUsage=critical,keyCertSign,cRLSign -keyout $out/ca.key -out $out/ca.crt

      # pebble's own https, behind the stand-in for the internet
      openssl req -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -subj /CN=pebble -addext subjectAltName=IP:127.0.0.1 -keyout $out/pebble.key -out pebble.csr
      openssl x509 -req -days 3650 -in pebble.csr -CA $out/ca.crt -CAkey $out/ca.key -copy_extensions copy -out $out/pebble.crt
    '';

  # image reference -> architecture -> hash of the archive `dockerTools.pullImage` fetches under the tag `host-vm-check` (`nix-prefetch-docker --final-image-tag host-vm-check`); the vm has no registry to pull from
  images = lib.importJSON ./images.json;

  # service -> the vendor ca it alone trusts, from the checkout, as an older revision's package may not name it
  pinnedCertificateAuthorities = {
    tapo-recordings = "${configuration.pkgs.tapo-recordings.cloudCa}";
  };

  # a value per secret key that passes for a token, the same on every build, so a hash in another secret or the stand-in for the internet can match it
  standIn = key: builtins.hashString "sha256" key;

  # the 256 bytes telegram knows a signed-in account by; the stand-in for the internet holds the same ones
  telegramAuthKey = key: lib.strings.replicate 4 (standIn key);

  # the host's entry in the tailnet's device list, which the control plane's configuration holds
  tailnetDevice = configuration: let
    controlPlane = lib.findFirst (host: host.config.services.headscale.enable) null (lib.attrValues configuration._module.specialArgs.inputs.self.nixosConfigurations);
  in
    controlPlane.config.networking.tailnet.devices.${configuration.config.networking.hostName};

  # pattern of a secret key -> command printing a value in the form its program checks; every other secret gets its stand-in
  secretForms = configuration: {
    "credentials/tailscale/auth-key" = _: "printf hskey-auth-%s-%s ${(tailnetDevice configuration).preauthKeyPrefix} ${standIn "credentials/tailscale/auth-key"}";

    # telegram's token form: the bot's id and a secret
    "(services/.+bot-token|credentials/telegram/bots/.+/token)" = groups: "printf %s:%s 1000000000 ${standIn (builtins.head groups)}";

    "services/.+/sentry-dsn" = _: "printf https://%s@sentry.invalid/1 $(openssl rand -hex 16)"; # sentry's sdk refuses a dsn that isn't a url

    "services/agentbox/knot/signing-key" = _: "openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:prime256v1";

    "services/amneziawg/(private-key|users/.+/preshared-key)" = _: "openssl rand -base64 32";

    "services/.+/s3[/-]access-key-id" = _: "printf GK%s $(openssl rand -hex 12)";

    "services/garage/node-key" = _: "openssl genpkey -algorithm ed25519";

    "services/headscale/(control-plane|derp)/private-key" = _: "printf privkey:%s $(openssl rand -hex 32)";
    "services/headscale/preauth-keys/.+/bcrypt-hash" = _: ''htpasswd -bnBC 10 "" $(openssl rand -hex 32) | cut --delimiter=: --fields=2 | tr -d "\n"'';

    # kurigram's session string: dc 2, api id 1, production, an auth key and a user id, for which the stand-in for the internet takes the key's first bytes too
    "(services/hilot/accounts/.+/session-string)" = groups: let
      authKey = telegramAuthKey (builtins.head groups);
    in ''printf '\002\000\000\000\001\000%s\000\000\000\000%s\000' ${authKey} ${lib.substring 0 4 authKey} | basenc --base64url | tr -d "=\n"'';

    "services/hilot/encryption-keys" = _: ''printf '["%s"]' $(openssl rand 32 | basenc --base64url)'';

    "services/nats/tokens/(.+)/hashed-token" = groups: ''mkpasswd --method=bcrypt_a ${standIn "services/${builtins.head groups}/nats-token"} | tr -d "\n"'';

    "services/niks3/cache/signing-keypair" = _: "nix --extra-experimental-features nix-command key generate-secret --key-name host-vm-check";

    "services/openssh/host-keys/(.+)" = groups: ''ssh-keygen -q -t ${builtins.head groups} -N "" -f key && cat key && rm key key.pub'';

    "services/postgresql/users/(.+)/hashed-password" = groups: "printf %s ${standIn "services/${builtins.head groups}/postgres-password"}"; # postgresql hashes a plain password itself
    "services/rabbitmq/users/(.+)/hashed-password" = groups: "{ printf salt; printf salt%s ${standIn "services/${builtins.head groups}/amqp-password"} | sha256sum | cut --delimiter=' ' --fields=1 | basenc --base16 --decode --ignore-garbage; } | base64 --wrap=0";
    "services/redis/users/(.+)/hashed-password" = groups: "printf %s ${builtins.hashString "sha256" (standIn "services/${builtins.head groups}/redis-password")}";

    "services/rspamd/dkim/.+/private-key" = _: "openssl genrsa 2048";

    "users/.+/hashed-password" = _: ''mkpasswd --method=yescrypt testbed | tr -d "\n"''; # every user signs in to the testbed with `testbed`
  };

  # what the containers trust the test's authority through: openssl's `SSL_CERT_FILE`, and for python programs a `certifi` that names the same file
  containerCertificates = hostPkgs.runCommand "host-vm-check-container-certificates" {} ''
    mkdir --parents $out/certifi

    cp ${certificateAuthority}/ca.crt $out

    cat >$out/certifi/__init__.py <<EOF
    def where():
        return "/host-vm-check/ca.crt"


    def contents():
        return open(where()).read()
    EOF
  '';

  # the key only the vms hold; one for both configurations, as activation decrypts the new secrets with the key the old one put in place
  ageKey = hostPkgs.runCommand "host-vm-check-age-key" {nativeBuildInputs = [hostPkgs.age];} "age-keygen --output=$out";

  # every secret under its own key in a copy of its sops file, encrypted for the vms' key
  sopsStub = configuration: let
    fileOf = secret: builtins.hashString "sha256" (toString secret.sopsFile);

    secrets = lib.attrValues configuration.config.sops.secrets;

    # a derivation per random value, so a switch to a configuration with other secrets keeps it, as on the real host
    valueOf = secret: let
      form = lib.findFirst (form: builtins.match form.name secret.key != null) null (lib.attrsToList (secretForms configuration));
    in
      if form == null
      then builtins.toFile "host-vm-check-secret" (standIn secret.key)
      else
        hostPkgs.runCommand "host-vm-check-secret-${lib.strings.sanitizeDerivationName secret.key}" {
          nativeBuildInputs = with hostPkgs; [
            # keep-sorted start
            apacheHttpd
            mkpasswd
            nix
            openssh
            openssl
            # keep-sorted end
          ];
        } ''
          {
            ${form.value (builtins.match form.name secret.key)}
          } >$out
        '';
  in {
    path =
      hostPkgs.runCommand "host-vm-check-sops-${configuration.config.networking.hostName}" {
        nativeBuildInputs = with hostPkgs; [
          # keep-sorted start
          age
          jq
          sops
          # keep-sorted end
        ];
      } ''
        mkdir $out

        recipient=$(age-keygen -y ${ageKey})

        ${lib.concatMapStringsSep "\n" (file: "echo '{}' >${file}.json") (lib.unique (map fileOf secrets))}

        ${lib.concatMapStringsSep "\n" (secret: ''
            # not `$(…)`: it drops the trailing newline a key file ends with
            jq --argjson path ${lib.escapeShellArg (builtins.toJSON (lib.splitString "/" secret.key))} --rawfile value ${valueOf secret} 'setpath($path; $value)' ${fileOf secret}.json >next.json
            mv next.json ${fileOf secret}.json
          '')
          secrets}

        for file in *.json; do
          sops encrypt --age=$recipient --input-type=json --output-type=yaml $file >$out/''${file%.json}.yaml
        done
      '';

    inherit fileOf;
  };

  # qemu emulates a guest of another architecture in software
  emulated = configuration.pkgs.stdenv.hostPlatform.system != hostPkgs.stdenv.hostPlatform.system;

  # how many times slower than on its own hardware the guest runs, which its start timeouts and the test's waits allow for
  slowdown =
    if emulated
    then 5
    else 1;

  # the configuration as a vm whose only network card sits next to the stand-in for the internet
  mkVm = configuration: number: extraModule: let
    sops = sopsStub configuration;

    qemuCommon = import "${configuration.pkgs.path}/nixos/lib/qemu-common.nix" {
      inherit lib;
      inherit (configuration.pkgs) stdenv;
    };

    btrfsRoot = configuration.config.fileSystems."/".fsType or null == "btrfs"; # the vm's root is ext4 by default, which the scrubs and snapshots of a btrfs host fail on

    # the containers whose images the test brings
    imagedContainers = lib.filterAttrs (_name: container: images ? ${container.image}) configuration.config.virtualisation.oci-containers.containers;

    # an image pinned by digest -> its name and digest
    parseImageReference = image: let
      reference = builtins.match "(.+/[^:]+)(:[^/]+)?@(sha256:.+)" image;
    in {
      name = builtins.elemAt reference 0;
      digest = builtins.elemAt reference 2;
    };

    imageStore = import ./image-store.nix {
      inherit hostPkgs;

      archives = map (image: let
        reference = parseImageReference image;
      in
        hostPkgs.dockerTools.pullImage {
          imageName = reference.name;
          imageDigest = reference.digest;
          hash = images.${image}.${configuration.pkgs.go.GOARCH};

          arch = configuration.pkgs.go.GOARCH;

          finalImageTag = "host-vm-check";
        }) (lib.unique (map (container: container.image) (lib.attrValues imagedContainers)));
    };
  in
    configuration.extendModules {
      modules = [
        # from the copy of nixpkgs the host's own modules come from, so modules both import are one
        ({modulesPath, ...}: {
          imports = [
            # keep-sorted start
            "${modulesPath}/../lib/testing/nixos-test-base.nix"
            "${modulesPath}/virtualisation/qemu-vm.nix"
            # keep-sorted end
          ];
        })

        {
          virtualisation = {
            host.pkgs = hostPkgs;

            memorySize = 8192; # a host running most of the services fills 4 GiB and the swap
            cores = 4;
            diskSize = 8192;

            additionalPaths = lib.concatMap (repository: repository.paths) (lib.attrValues repositories);

            qemu = {
              package = hostPkgs.qemu_test; # the test base takes the guest's own build, which a host of another architecture runs emulated too

              networkingOptions = lib.mkForce (qemuCommon.qemuNICFlags 1 1 number);

              drives = lib.optionals (imagedContainers != {}) [
                {
                  name = "image-store";

                  file = "${imageStore}/disk-image.qcow2";

                  driveExtraOpts = {
                    format = "qcow2";
                    readonly = "on";
                  };
                }
              ];

              options =
                # an nvme disk that reports its health stands in for the disks smartd watches on the host
                lib.optionals configuration.config.services.smartd.enable ["-blockdev driver=null-co,node-name=smart-disk,size=1073741824 -device nvme,serial=host-vm-check,drive=smart-disk"]
                # qemu takes the last `-cpu` and `-smp`
                ++ lib.optionals emulated [
                  "-cpu neoverse-n1" # the cpu of oracle's ampere a1 machines the aarch64 hosts run on; `max` adds sve and pointer authentication they lack, which the emulation runs slowest
                  "-smp $(${lib.getExe' hostPkgs.coreutils "nproc"})" # each emulated core runs on a thread of its own, so the guest gets every thread of the machine running the test
                ];
            };

            useDefaultFilesystems = !btrfsRoot;

            # the vm's disk stands in for the host's disks; the other mounts come along
            fileSystems =
              lib.filterAttrs (_mountPoint: fileSystem: !lib.hasPrefix "/dev/" fileSystem.device) configuration.config.fileSystems
              // lib.optionalAttrs btrfsRoot {
                "/" = {
                  device = "/dev/disk/by-id/virtio-root";
                  fsType = "btrfs";

                  autoFormat = true;
                };
              }
              // lib.optionalAttrs (imagedContainers != {}) {
                "/run/host-vm-check-images" = {
                  device = "/dev/disk/by-label/image-store";
                  fsType = "ext4";

                  options = ["ro"];
                };
              };

            containers.storage.settings.storage.options.additionalimagestores = lib.mkIf (imagedContainers != {}) ["/run/host-vm-check-images/storage"];

            # the containers run the images of the store, under a tag, as a loaded archive no longer carries its digest
            oci-containers.containers =
              lib.mapAttrs (_name: container: {
                image = lib.mkForce "${(parseImageReference container.image).name}:host-vm-check";

                environment = {
                  SSL_CERT_FILE = "/host-vm-check/ca.crt";
                  PYTHONPATH = "/host-vm-check";
                };

                volumes = ["${containerCertificates}:/host-vm-check:ro"];
              })
              imagedContainers;
          };

          # a server's configuration names the network card it brings up; the vm's card takes that name
          systemd.network.links."10-host-vm-check" = lib.mkIf (configuration.config.networking.interfaces != {}) {
            matchConfig.MACAddress = qemuCommon.qemuNicMac 1 number;
            linkConfig.Name = lib.head (lib.attrNames configuration.config.networking.interfaces);
          };

          # a swap file on the vm's disk stands in for the host's swap
          swapDevices = lib.mkIf (configuration.config.swapDevices != []) (lib.mkVMOverride [
            {
              device = "/var/lib/swapfile";
              size = 512;
            }
          ]);

          system.switch.enable = true; # the test base leaves it out unless the configuration has specialisations

          security.pki.certificateFiles = ["${certificateAuthority}/ca.crt"];

          systemd.services = lib.mkMerge [
            {backdoor.restartIfChanged = false;} # the switch runs in this shell and dies with it

            # services that trust only their vendor's ca read the test's in its place
            (lib.mapAttrs (_service: file: {serviceConfig.BindReadOnlyPaths = ["${certificateAuthority}/ca.crt:${file}"];}) (lib.intersectAttrs configuration.config.systemd.services pinnedCertificateAuthorities))

            # authentik starts on a database that is already migrated, the way it does on the host
            (lib.mkIf (configuration.config.services.authentik.enable or false) {
              host-vm-check-authentik-database = {
                requiredBy = ["authentik-migrate.service"];

                before = ["authentik-migrate.service"];
                after = ["postgresql.target"];
                requires = ["postgresql.target"];

                unitConfig.ConditionPathExists = "!%S/%N"; # a switch that restarts postgresql starts this again, on a database that is already there

                serviceConfig = {
                  Type = "oneshot";

                  RemainAfterExit = true;

                  User = "postgres";

                  StateDirectory = "%N";

                  # the tables belong to the role that restores them
                  ExecStart = "${lib.getExe' configuration.config.services.postgresql.package "psql"} --quiet --set=ON_ERROR_STOP=1 --command='SET ROLE authentik' --file=${import ./authentik-database.nix {
                    inherit hostPkgs;
                    inherit (configuration._module.specialArgs.inputs.authentik-nix.legacyPackages.${hostPkgs.stdenv.hostPlatform.system}.authentikComponents) authentikComponents;

                    postgresql = hostPkgs."postgresql_${lib.versions.major configuration.config.services.postgresql.package.version}";
                  }} authentik";
                };
              };
            })

            (lib.mkIf configuration.config.services.garage.enable {garage.serviceConfig.ExecStart = lib.mkForce "${lib.getExe configuration.config.services.garage.package} server --single-node";})
            (lib.mkIf (configuration.config.systemd.services ? garage-layout) {garage-layout.script = lib.mkForce "true";}) # `--single-node` already gave the node everything

            # start timeouts stretch with the guest's slowdown
            (lib.mkIf emulated (lib.mapAttrs (_service: service: {
                serviceConfig = lib.mapAttrs (_setting: timeout:
                  lib.mkForce (
                    if lib.isInt timeout
                    then timeout * slowdown
                    else lib.concatStringsSep " " (lib.replicate slowdown timeout) # systemd sums the parts of a time span
                  )) (lib.filterAttrs (setting: timeout: lib.elem setting ["TimeoutSec" "TimeoutStartSec"] && timeout != "infinity") service.serviceConfig);
              })
              configuration.config.systemd.services))
          ];

          system.activationScripts = {
            # the key goes where the host keeps its own, before any secret decrypts; sops refuses a key file in the store
            host-vm-check-age-key = lib.stringAfter ["specialfs"] "install -D --mode=0400 ${ageKey} ${configuration.config.sops.age.keyFile}";

            # the users' passwords decrypt before the activation puts `/etc` in place
            setupSecretsForUsers = lib.mkIf (lib.any (secret: secret.neededForUsers) (lib.attrValues configuration.config.sops.secrets)) {deps = ["host-vm-check-age-key"];};
            setupSecrets.deps = ["host-vm-check-age-key"];
          };

          # a garage node of a cluster holds everything alone, as the vm can't reach the others
          services.garage.settings.replication_factor = lib.mkIf configuration.config.services.garage.enable (lib.mkForce 1);

          sops = {
            validateSopsFiles = false; # the copies are built, so checking them would build them during evaluation

            secrets = lib.mapAttrs (_name: secret: {sopsFile = lib.mkForce "${sops.path}/${sops.fileOf secret}.yaml";}) configuration.config.sops.secrets;
          };
        }

        extraModule
      ];
    };

  fresh = mkVm configuration 2 {};

  # name -> configuration of the host vms the driver starts by their scripts
  vms =
    {
      inherit fresh;
    }
    // lib.optionalAttrs (base != null) {
      upgraded = mkVm base 3 {
        system.extraDependencies = [fresh.config.system.build.toplevel]; # the switch target, rooted by the running system, so the store's automatic garbage collection on low space keeps it
      };
    };

  # whether the stand-in for the internet runs a control plane the host joins, as a python literal
  tailnet =
    if configuration.config.services.tailscale.enable
    then "True"
    else "False";
in
  hostPkgs.testers.runNixOSTest {
    name = "host-vm-check-${configuration.config.networking.hostName}";

    nodes.world = import ./world {
      inherit certificateAuthority;

      githubRepositories = lib.mapAttrs (_repository: repository: removeAttrs repository ["paths"]) repositories;

      # the shares the host mounts over nfs, as server address and path
      nfsShares = map (fileSystem: let
        device = lib.splitString ":" fileSystem.device;
      in {
        address = lib.head device;
        path = lib.last device;
      }) (lib.filter (fileSystem: lib.elem fileSystem.fsType ["nfs" "nfs4"]) (lib.attrValues configuration.config.fileSystems));

      # the control plane the host's `tailscale up` names
      loginServer =
        if configuration.config.services.tailscale.enable
        then lib.removePrefix "--login-server=" (lib.findFirst (lib.hasPrefix "--login-server=") null configuration.config.services.tailscale.extraUpFlags)
        else null;

      tailnetKey = {
        inherit (tailnetDevice configuration) preauthKeyPrefix;

        secret = standIn "credentials/tailscale/auth-key";
      };

      telegramAuthKeys = map (secret: telegramAuthKey secret.key) (lib.filter (secret: builtins.match "services/hilot/accounts/.+/session-string" secret.key != null) (lib.attrValues configuration.config.sops.secrets));

      # hilot's own version of the library, so both sides speak the same version of telegram's schema
      kurigram = lib.findFirst (package: package.name == "kurigram") null (lib.importTOML "${configuration._module.specialArgs.inputs.hilot}/uv.lock").package;

      # how many addresses are below the one the host has on the real tailnet; only the dns of the control plane listens on its own address
      takenAddresses =
        if configuration.config.services.headscale.enable
        then lib.toInt (lib.last (lib.splitString "." (lib.head configuration.config.services.headscale.settings.dns.nameservers.split.${configuration.config.networking.domain}))) - 1
        else 0;
    };

    driverConfiguration.vms =
      lib.mapAttrs (name: vm: {
        inherit name;

        start_script = lib.getExe vm.config.system.build.vm;
      })
      vms;

    globalTimeout = 60 * 60 * slowdown; # past the bounds of the test's own waits, which name the units that fail

    testScript = ''
      ${builtins.readFile ./test.py}

      main(world=world, fresh=fresh, upgraded=${
        if base == null
        then "None"
        else "upgraded"
      }, toplevel="${fresh.config.system.build.toplevel}", tailnet=${tailnet}, slowdown=${toString slowdown})
    '';

    # the testbed: the host in a window beside the same stand-in for the internet, until the window closes
    interactive = {
      extraDriverArgs = lib.mkForce []; # run the script, not a python shell

      nodes.world.virtualisation.graphics = false; # the stand-in for the internet has nothing to show

      driverConfiguration.vms.fresh.start_script = lib.mkForce (lib.getExe
        (mkVm configuration 2 {
          virtualisation = {
            qemu = {
              package = lib.mkForce hostPkgs.qemu; # `qemu_test` the tests run on has no display

              options = ["-vga none -device virtio-vga,xres=1920,yres=1080"]; # open at full hd
            };
          };

          services = {
            displayManager.autoLogin = {
              enable = true;

              user = "hilorioze";
            };

            getty.autologinUser = "hilorioze";
          };
        }).config.system.build.vm);

      globalTimeout = lib.mkForce (24 * 60 * 60); # the driver ends every run after a bound; a day keeps the window

      testScript = lib.mkForce ''
        ${builtins.readFile ./test.py}

        show(world=world, fresh=fresh, tailnet=${tailnet})
      '';
    };
  }
