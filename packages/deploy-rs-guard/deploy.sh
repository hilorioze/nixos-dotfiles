#!/usr/bin/env bash
# a host commit that was once on the main branch is rewritten there since (autosquash, signing, rebase onto origin, a reset onto rebuilt commits), not dropped, when every move that took it off the branch went to a commit holding the changes it left, and the rollout builds on that branch's tip
was_on_main() {
  local main entry entries holds=() index merged

  # the branch of the main checkout, whichever worktree the flake comes from
  main=$(git -C "$repository" worktree list --porcelain)
  main=${main#*$'\nbranch '}
  main=${main%%$'\n'*}

  git -C "$repository" merge-base --is-ancestor "$main" "$commit" || return 1

  # newest first
  mapfile -t entries < <(git -C "$repository" reflog show --format=%H "$main")
  for entry in "${entries[@]}"; do
    git -C "$repository" merge-base --is-ancestor "$locked_deployed" "$entry" && holds+=(1) || holds+=(0)
  done

  [[ ${holds[*]} == *1* ]] || return 1

  for ((index = 1; index < ${#entries[@]}; index++)); do
    ((holds[index] && !holds[index - 1])) || continue

    # merging the left tip into the new one changes nothing when the move kept its changes; a reset that dropped them would bring them back
    merged=$(git -C "$repository" merge-tree --write-tree --no-messages "${entries[index - 1]}" "${entries[index]}") || return 1
    [[ $merged == $(git -C "$repository" rev-parse "${entries[index - 1]}^{tree}") ]] || return 1
  done
}

# `--replace` rolls out over changes the hosts run
replace=
arguments=()
ssh_options=()
targets=()
for ((index = 1; index <= $#; index++)); do
  argument=${!index}
  if [[ $argument == --replace ]]; then
    replace=1

    continue
  fi

  arguments+=("$argument")

  if [[ $argument == --ssh-opts ]]; then
    index=$((index + 1))
    arguments+=("${!index}")
    read -ra ssh_options <<<"${!index}"
  elif [[ $argument == *#* ]]; then
    targets+=("$argument")
  fi
done

# without a target deploy-rs rolls out every node of `.`, which this script can't lock one by one
if [[ ${#targets[@]} -eq 0 ]]; then
  [[ " ${arguments[*]} " =~ \ (-h|--help|-V|--version)\  ]] && exec deploy "${arguments[@]}"

  echo "name the nodes to deploy as <flake>#<node>" >&2

  exit 1
fi

# one run of this script locks one node, then runs itself for the next node; every run locks in the same order, so two rollouts sharing nodes can't wait on each other forever
if [[ -v DEPLOY_RS_GUARD_PENDING ]]; then
  read -ra pending <<<"$DEPLOY_RS_GUARD_PENDING"
else
  # one lock per node, however many of its profiles the rollout names; a second ssh session waiting on the same lock would never get it
  declare -A node_targets
  for target in "${targets[@]}"; do
    node=${target#*#}
    node_targets[${node%%.*}]=$target
  done

  mapfile -t pending < <(printf '%s\n' "${node_targets[@]}" | sort --field-separator='#' --key=2)
fi

target=${pending[0]}
flake=${target%#*}
node=${target#*#}
node=${node%%.*}

# the node's login, then the node's own ssh options
mapfile -t connection < <(nix eval --raw "$flake#deploy.nodes.$node" --apply 'node: builtins.concatStringsSep "\n" (["${node.sshUser}@${node.hostname}"] ++ node.sshOpts or [])')
destination=${connection[0]}
[[ ${#ssh_options[@]} -eq 0 ]] && ssh_options=("${connection[@]:1}") # `--ssh-opts` replaces them, as in deploy-rs

# the lock on the host is held until this script closes the connection; the host's revision comes over the same login, empty until a rollout records one
coproc lock {
  ssh "${ssh_options[@]}" "$destination" 'set -e; exec 9>deploy.lock; flock --nonblock 9 || { echo waiting; flock 9; }; echo locked; nixos-version --configuration-revision 2>/dev/null || echo; exec cat'
}
lock_pid=$!

read -r state <&"${lock[0]}"
if [[ $state == waiting ]]; then
  echo "waiting for another deploy to $destination" >&2
  read -r state <&"${lock[0]}"
fi

read -r deployed <&"${lock[0]}"

# checked once every lock is held: the wait for a later lock may be spent moving HEAD
locked=${DEPLOY_RS_GUARD_LOCKED-}"$target $destination ${deployed:--}"$'\n'

if [[ ${#pending[@]} -gt 1 ]]; then
  DEPLOY_RS_GUARD_PENDING="${pending[*]:1}" DEPLOY_RS_GUARD_LOCKED=$locked "$0" "$@" <&0 & # background jobs read `/dev/null` otherwise
else
  while read -r locked_target locked_destination locked_deployed; do
    [[ $locked_deployed == - || -n $replace ]] && continue

    # the checkout or worktree the flake comes from: `.`, a path or `git+file://<path>?rev=…`
    locked_flake=${locked_target%#*}
    repository=${locked_flake#git+file://}
    repository=${repository%%\?*}

    if [[ $locked_flake =~ [?\&]rev=([0-9a-f]{40}) ]]; then
      commit=${BASH_REMATCH[1]}
    else
      commit=$(git -C "$repository" rev-parse HEAD)
    fi

    if [[ $locked_deployed == *-dirty ]]; then
      echo "$locked_destination runs uncommitted changes on top of ${locked_deployed%-dirty}; add --replace to drop them" >&2

      exit 1
    fi

    if ! git -C "$repository" cat-file -e "$locked_deployed^{commit}" 2>/dev/null; then
      echo "$locked_destination runs $locked_deployed, which this repository doesn't have; fetch it or add --replace" >&2

      exit 1
    fi

    # merging the host's commit into the rollout leaves its tree unchanged when it already holds the host's changes
    if merged=$(git -C "$repository" merge-tree --write-tree --no-messages "$commit" "$locked_deployed"); then
      [[ $merged == $(git -C "$repository" rev-parse "$commit^{tree}") ]] && continue
    elif [[ $? == 1 ]]; then
      # only resolve conflicts this way; a clean merge that changes the tree would restore missing files or edits
      was_on_main && continue
    else
      exit 1
    fi

    echo "can't verify that the rollout includes $locked_deployed on $locked_destination; rebase onto it or add --replace:" >&2
    git -C "$repository" log --oneline "$commit..$locked_deployed" >&2

    exit 1
  done < <(printf '%s' "$locked")

  deploy "${arguments[@]}" <&0 &
fi
rollout=$!

# the rollout must not outlive the lock this script holds
trap 'kill "$rollout" 2>/dev/null || true' EXIT

# a lost lock lets another deploy check the old revision and roll out next to this one
wait -n -p finished "$rollout" "$lock_pid" && result=0 || result=$?
if [[ $finished != "$rollout" ]]; then
  echo "lost the lock on $destination; stopping the rollout" >&2
  kill "$rollout"
  wait "$rollout" || true

  exit 1
fi

exit "$result"
