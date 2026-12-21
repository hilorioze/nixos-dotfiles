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

# the images the test brings, fetched the way `dockerTools.pullImage` does but logged in, so the build finds the private ones in the store
authfile=$XDG_RUNTIME_DIR/host-vm-check/auth.json
skopeo login --authfile=$authfile --username=hilorioze --password-stdin ghcr.io <"${XDG_CONFIG_HOME:-$HOME/.config}/host-vm-check/ghcr-access-token"

containers=$(nix eval --json "$flake#nixosConfigurations.$host" --apply 'host: {arch = host.pkgs.go.GOARCH; images = map (container: container.image) (builtins.attrValues host.config.virtualisation.oci-containers.containers);}')

while IFS=$'\t' read -r reference arch hash; do
  image_name=${reference%@*}
  image_name=${image_name%:*}

  name=docker-image-$image_name-host-vm-check.tar
  name=${name//[\/:]/-}

  if nix path-info "$(nix-store --print-fixed-path sha256 "$(nix hash convert --hash-algo sha256 --to nix32 "$hash")" "$name")" &>/dev/null; then
    continue
  fi

  archive=$(mktemp --directory)/$name
  skopeo --insecure-policy --override-os=linux --override-arch="$arch" copy --src-authfile=$authfile "docker://$image_name@${reference##*@}" "docker-archive://$archive:$image_name:host-vm-check"

  if [[ $(nix hash file --type sha256 --sri "$archive") != "$hash" ]]; then
    echo "$reference ($arch): the archive doesn't match its hash in images.json" >&2

    exit 1
  fi

  nix-store --add-fixed sha256 "$archive" >/dev/null
  rm --recursive "${archive%/*}"
done < <(jq --raw-output --argjson containers "$containers" 'to_entries[] | select(.key | IN($containers.images[])) | [.key, $containers.arch, .value[$containers.arch]] | @tsv' "$flake/tests/hosts/images.json")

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

nix build --no-link --print-out-paths --print-build-logs --impure --argstr flake "$flake" --argstr host "$host" --argstr base "${base-}" --argstr githubRepositories "$repositories" --expr '
  {
    # keep-sorted start
    base,
    flake,
    githubRepositories,
    host,
    # keep-sorted end
  }: let
    checkout = builtins.getFlake "git+file://${flake}";
  in
    import "${checkout}/tests/hosts" {
      configuration = checkout.nixosConfigurations.${host};
      base =
        if base == ""
        then null
        else (builtins.getFlake "git+file://${flake}?rev=${base}").nixosConfigurations.${host};

      githubRepositories = builtins.fromJSON githubRepositories;

      hostPkgs = checkout.inputs.nixpkgs.legacyPackages.${builtins.currentSystem};
    }
'
