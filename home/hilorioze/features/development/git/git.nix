{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  programs = {
    zsh.oh-my-zsh.plugins = ["git"];

    git = {
      enable = true;

      settings = {
        user = {
          name = "hilorioze";
          email = "hilorioze@hilorioze.com";
        };

        init.defaultBranch = "main";

        pull.rebase = true;

        rebase.autoSquash = true; # fold `fixup!` commits into their targets on `git rebase -i`

        # fold `fixup!` commits and sign unsigned ones by `user.email` before a push from any client (vscode sync too); the push stops, the next one sends the rewritten branch
        hook.fold-and-sign = {
          event = "pre-push";

          command = lib.getExe (pkgs.writeShellApplication {
            name = "fold-and-sign";

            text = ''
              mapfile -t updates

              # check every ref before rewriting any commits; git runs the other `pre-push` hooks even if one fails
              for update in "''${updates[@]}"; do
                read -r local_ref local_sha remote_ref remote_sha <<<"$update"

                [[ $local_sha =~ ^0+$ ]] && continue

                if [[ $local_ref == HEAD ]]; then
                  local_ref=$(git rev-parse --symbolic-full-name HEAD)
                fi

                if [[ $local_ref == refs/heads/worktree-* || $remote_ref == refs/heads/worktree-* ]]; then
                  printf 'refusing to push a local worktree branch: %s -> %s\n' "$local_ref" "$remote_ref" >&2

                  exit 1
                fi

                # existing pull requests can be checked out under `.claude/worktrees/`
                [[ $remote_ref == refs/heads/* && $remote_sha =~ ^0+$ ]] || continue

                worktree=$(git for-each-ref --format='%(worktreepath)' -- "$local_ref")
                if [[ $PWD == */.claude/worktrees/* || $worktree == */.claude/worktrees/* ]]; then
                  printf 'refusing to publish %s from a local worktree\n' "$remote_ref" >&2

                  exit 1
                fi
              done

              remote=$1

              email=$(git config user.email)
              signing=$(git config --type=bool --default=false commit.gpgSign)

              # unsigned commits by `user.email` the remote lacks, newest first
              unsigned() {
                if [[ $signing == true ]]; then
                  git log --author="$email" --fixed-strings --format='%G?%H' "$1" --not "''${known[@]}" | sed --quiet 's/^N//p'
                fi
              }

              for update in "''${updates[@]}"; do
                read -r local_ref local_sha _ remote_sha <<<"$update"

                [[ $local_sha =~ ^0+$ ]] && continue # a deleted ref pushes no commits

                known=(--remotes="$remote")
                git cat-file -e "$remote_sha^{commit}" 2>/dev/null && known+=("$remote_sha") # also covers pushes to a url without remote-tracking refs

                fixups=$(git rev-list --extended-regexp --grep='^(fixup|squash|amend)! ' "$local_sha" --not "''${known[@]}")

                [[ -z $fixups && -z $(unsigned "$local_sha") ]] && continue

                if [[ $local_ref != "$(git symbolic-ref HEAD)" ]]; then
                  printf '%s has fixup or unsigned commits; fold and sign them first: git rebase --autosquash --no-ff <base>\n' "$local_ref" >&2
                  exit 1
                fi

                if [[ -n $fixups ]]; then
                  git rebase --autosquash --autostash "$(git rev-list "$local_sha" --not "''${known[@]}" | tail --lines=1)~"

                  # their targets are already pushed, so folding them rewrites the remote
                  if [[ -n $(git rev-list --extended-regexp --grep='^(fixup|squash|amend)! ' HEAD --not "''${known[@]}") ]]; then
                    printf 'fixup commits of pushed commits; fold them with git rebase --autosquash <base> and force-push\n' >&2
                    exit 1
                  fi
                fi

                # a rebase signs only the commits it rewrites; the ones before the first folded commit stay unsigned
                oldest_unsigned=$(unsigned HEAD | tail --lines=1)
                [[ -n $oldest_unsigned ]] && git rebase --no-ff --autostash "$oldest_unsigned~"

                printf 'folded and signed the commits; push again\n' >&2
                exit 1
              done
            '';
          });
        };

        alias = {
          aa = "add --all";
          cm = "commit --message";
          f = "fetch --all";
          ps = "push";
          pf = "push --force-with-lease"; # safe force push, checks remote state
          pl = "pull";
          s = "status --short --branch";
          l = "log --oneline --graph --decorate --all";
          st = "stash";
          stl = "stash list";
          stp = "stash pop";
        };
      };
    };
  };

  home.shellAliases.g = lib.getExe config.programs.git.package;
}
