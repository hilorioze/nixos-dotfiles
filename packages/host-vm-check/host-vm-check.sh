#!/usr/bin/env bash
# usage: host-vm-check [--no-switch] <host> [<revision>]
if [[ $1 == --no-switch ]]; then
  no_switch=1
  shift
fi

host=$1

# the checkout the command runs in, uncommitted changes included
flake=$(git rev-parse --show-toplevel)

if [[ -v no_switch ]]; then
  echo "checking $host: a cold boot of the checkout" >&2
else
  # the revision the host runs, read as `agent`, whose logins don't raise an alert
  if [[ $# -ge 2 ]]; then
    base=$2
  else
    mapfile -t connection < <(nix eval --raw "$flake#deploy.nodes.$host" --apply 'node: builtins.concatStringsSep "\n" (["agent@${node.hostname}"] ++ node.sshOpts or [])')
    base=$(ssh "${connection[@]:1}" "${connection[0]}" nixos-version --configuration-revision)
  fi

  echo "checking $host: a cold boot of the checkout, a switch to it from $base" >&2
fi

# the images the host's containers run, at the digests it pins; some are private
authfile=$XDG_RUNTIME_DIR/host-vm-check/auth.json
skopeo login --authfile=$authfile --username=hilorioze --password-stdin ghcr.io <"${XDG_CONFIG_HOME:-$HOME/.config}/host-vm-check/ghcr-access-token"

# links named by digest to the archives in the store, so an image is pulled again only after a garbage collection
archives=${XDG_CACHE_HOME:-$HOME/.cache}/host-vm-check/images
mkdir --parents "$archives"

images={}

while read -r reference; do
  digest=${reference##*@}

  image_name=${reference%@*}
  image_name=${image_name%:*}

  if [[ ! -e $archives/$digest ]]; then
    archive=$(mktemp --directory)/${image_name##*/}.tar
    skopeo --insecure-policy --override-os=linux --override-arch=amd64 copy --src-authfile=$authfile "docker://$image_name@$digest" "docker-archive://$archive:$image_name:host-vm-check"
    ln --symbolic --force "$(nix store add-file "$archive")" "$archives/$digest"
    rm --recursive "${archive%/*}"
  fi

  images=$(jq --compact-output --arg image_name "$image_name" --arg archive "$(readlink "$archives/$digest")" '.[$image_name] = $archive' <<<"$images")
done < <(nix eval --json "$flake#nixosConfigurations.$host" --apply 'host: map (container: container.image) (builtins.attrValues host.config.virtualisation.oci-containers.containers)' | jq --raw-output 'unique[]')

# the repositories the host's agentboxes install their first system from, at their latest commit, with that system from the binary cache and the flake inputs its evaluation reads
github_access=(--option access-tokens "github.com=$(gh auth token)")
repositories={}

while IFS=$'\t' read -r name repository; do
  read -r rev tree < <(gh api "repos/$repository/commits/HEAD" --jq '[.sha, .commit.tree.sha] | @tsv')

  archive=$(mktemp --directory)/${repository#*/}-$rev.tar.gz
  gh api "repos/$repository/tarball/$rev" >"$archive"
  tarball=$(nix store add-file "$archive")
  rm --recursive "${archive%/*}"

  if ! toplevel=$(nix build "${github_access[@]}" --no-link --print-out-paths --max-jobs 0 "github:$repository/$rev#nixosConfigurations.agentbox-$name.config.system.build.toplevel"); then
    echo "$repository at $rev: the system isn't in the binary cache yet; run the \`cache-agentboxes\` workflow" >&2

    exit 1
  fi

  inputs=$(nix flake archive "${github_access[@]}" --json "github:$repository/$rev" | jq --compact-output '[.. | objects | .path // empty]')

  repositories=$(jq --compact-output --arg repository "$repository" --arg rev "$rev" --arg tree "$tree" --arg tarball "$tarball" --arg toplevel "$toplevel" --argjson inputs "$inputs" '.[$repository] = {rev: $rev, tree: $tree, tarball: $tarball, paths: ([$toplevel] + $inputs)}' <<<"$repositories")
done < <(nix eval --json "$flake#nixosConfigurations.$host" --apply 'host: host.config.virtualisation.agentbox.machines or {}' | jq --raw-output 'to_entries[] | [.key, (.value.flake | ltrimstr("github:"))] | @tsv')

nix build --no-link --print-out-paths --print-build-logs --impure --argstr flake "$flake" --argstr host "$host" --argstr base "${base-}" --argstr githubRepositories "$repositories" --argstr images "$images" --expr '
  {
    # keep-sorted start
    base,
    flake,
    githubRepositories,
    host,
    images,
    # keep-sorted end
  }: let
    checkout = builtins.getFlake "git+file://${flake}";
  in
    import "${checkout}/tests/hosts" {
      host = checkout.nixosConfigurations.${host};
      base =
        if base == ""
        then null
        else (builtins.getFlake "git+file://${flake}?rev=${base}").nixosConfigurations.${host};

      githubRepositories = builtins.fromJSON githubRepositories;
      images = builtins.fromJSON images;

      hostPkgs = checkout.inputs.nixpkgs.legacyPackages.${builtins.currentSystem};
    }
'
