{
  # keep-sorted start
  checkHealth,
  lib,
  pkgs,
  profile,
  recoverServices,
  # keep-sorted end
}: let
  waitForHealth = pkgs.writeShellScript "wait-for-deploy-health" ''
    consecutive=0
    until ((consecutive == 3)); do
      if ${checkHealth}; then
        ((consecutive+=1))
      else
        consecutive=0
      fi

      if ((consecutive < 3)); then
        ${lib.getExe' pkgs.coreutils "sleep"} 3
      fi
    done
  '';

  switchProfile = pkgs.writeShellScript "deploy-rs-activate" ''
    set -eu
    ${profile}/deploy-rs-activate

    # don't let deploy-rs create its confirmation canary while the services are still down
    if [[ ''${DEPLOY_RS_GUARD_TARGET:-} == "$(readlink -e "$PROFILE")" ]]; then
      [[ $(readlink -e /run/current-system/init) == "$(readlink -e "$PROFILE/init")" ]]
      ${lib.getExe' pkgs.coreutils "timeout"} --kill-after=5 180 ${waitForHealth}
    fi
  '';

  runActivation = pkgs.writeShellScript "run-deploy-activation" ''
    set -euo pipefail
    export PATH=${lib.makeBinPath (with pkgs; [
      # keep-sorted start
      coreutils
      gnused
      systemd
      # keep-sorted end
    ])}:/run/current-system/sw/bin

    closure=$1
    shift
    [[ $closure =~ ^/nix/store/([a-z0-9]{32})- ]]
    hash=''${BASH_REMATCH[1]}

    system=/nix/var/nix/profiles/system
    [[ " $* " == *" --profile-path $system "* || " $* " == *' --profile-user root --profile-name system '* ]]
    previous=$(readlink -e $system)
    if [[ " $* " == *' revoke '* ]]; then
      [[ $previous == "$closure" ]] # a later node failed; only revoke the generation from this rollout
    else
      [[ " $* " == *" activate $closure "* && $previous != "$closure" ]]
      export DEPLOY_RS_GUARD_TARGET=$closure
    fi

    [[ -x $previous/deploy-rs-activate && -x $previous/init ]]
    [[ $(readlink -e /run/current-system/init) == "$(readlink -e "$previous/init")" ]]
    timeout --kill-after=5 60 ${waitForHealth}

    # keep the exact pre-switch profile alive even if deploy-rs rolls back and deletes a generation
    root=/nix/var/nix/gcroots/deploy-rs-guard
    ln --symbolic --no-target-directory "$previous" $root
    if timeout --kill-after=15 1500 ${profile}/activate-rs "$@" &&
      [[ $(readlink -e $system) != "$previous" ]] &&
      [[ ! -v DEPLOY_RS_GUARD_TARGET || $(readlink -e $system) == "$closure" ]] &&
      [[ $(readlink -e /run/current-system/init) == "$(readlink -e $system/init)" ]] &&
      timeout --kill-after=5 180 ${waitForHealth}; then
      unlink $root

      exit 0
    fi

    # a disconnected client can leave either signal behind for the next `wait` on this closure
    rm --force "/tmp/deploy-rs-canary-$hash" "/tmp/deploy-rs-cancel-$hash"
    echo "activation failed; checking the rollback to $previous" >&2
    if [[ $(readlink -e $system) != "$previous" ]] || [[ $(readlink -e /run/current-system/init) != "$(readlink -e "$previous/init")" ]] || ! timeout --kill-after=5 30 ${waitForHealth}; then
      timeout --kill-after=5 60 nix-env --profile $system --set "$previous"
      rollback=0
      PROFILE=$previous timeout --kill-after=15 420 "$previous/deploy-rs-activate" || rollback=$?
      ${recoverServices}
      if ((rollback != 0)); then
        echo "rollback activation failed ($rollback); keeping $root" >&2

        exit 1
      fi
    fi

    [[ $(readlink -e $system) == "$previous" ]]
    [[ $(readlink -e /run/current-system/init) == "$(readlink -e "$previous/init")" ]]
    timeout --kill-after=5 180 ${waitForHealth}
    unlink $root
    echo "restored $previous" >&2

    exit 1
  '';

  activate = pkgs.writeShellScript "activate-rs" ''
    set -eu
    case " $* " in
      *' --dry-activate '* | *' wait '*) exec ${profile}/activate-rs "$@" ;;
      *' --test '* | *' --boot '*) echo 'the recovery guard requires a full switch' >&2; exit 1 ;;
      *' revoke '*) ;;
      *) [[ " $* " == *' --magic-rollback '* && " $* " == *' --auto-rollback '* && " $* " == *' --temp-path /tmp '* ]] ;;
    esac

    # the fixed unit name also excludes a second switch after the ssh lock disappears
    exec ${lib.getExe' pkgs.systemd "systemd-run"} --unit=deploy-rs-guard --wait --collect --service-type=exec --expand-environment=no --property=RuntimeMaxSec=45min ${runActivation} "''${0%/activate-rs}" "$@"
  '';
in
  pkgs.symlinkJoin {
    name = "guarded-${profile.name}";

    paths = [profile];

    postBuild = ''
      ln --symbolic --force ${activate} $out/activate-rs
      ln --symbolic --force ${switchProfile} $out/deploy-rs-activate
    '';
  }
