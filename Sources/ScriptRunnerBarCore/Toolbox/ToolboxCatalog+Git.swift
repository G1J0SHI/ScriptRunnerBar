extension ToolboxCatalog {
    /// Everyday git, for one repo or every repo in a folder.
    static let git: [ToolboxScript] = [
        ToolboxScript(.git, "git-dashboard.sh", #"""
        #!/bin/zsh
        # @name: Git Dashboard
        # @description: Branch, uncommitted changes and ahead/behind for every repo in a folder
        # @args: [folder]  (default: your code folder: ~/Code, ~/Developer, ~/Projects, ~/dev, ~/src, ~/repos or ~/workspace)

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "Git Dashboard"
        \#(ToolboxSnippets.repoRoot)
        note "${root/#$HOME/~}"
        print

        found=0 dirty=0 unsynced=0
        for gitdir in \#(ToolboxSnippets.gitDirs); do
          repo="${gitdir:h}"
          (( found++ ))
          branch=$(git -C "$repo" symbolic-ref --short -q HEAD || git -C "$repo" rev-parse --short HEAD 2>/dev/null)
          changes=$(git -C "$repo" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
          counts=$(git -C "$repo" rev-list --left-right --count '@{upstream}...HEAD' 2>/dev/null)
          if [[ -n "$counts" ]]; then
            ahead=${counts##*[[:space:]]} behind=${counts%%[[:space:]]*}
            sync="↑$ahead ↓$behind"
            (( ahead + behind )) && (( unsynced++ ))
          else
            sync="no upstream"
          fi
          if (( changes > 0 )); then
            colour=$AMBER state="$changes changed"; (( dirty++ ))
          else
            colour=$GREEN state="clean"
          fi
          clip "${repo#$root/}" 30; name=$REPLY
          clip "$branch" 24
          printf '   %s●%s  %-30s %-24s %s%-12s%s %s%s%s\n' "$colour" "$RESET" "$name" "$REPLY" \
            "$colour" "$state" "$RESET" "$DIM" "$sync" "$RESET"
        done

        print
        if (( found == 0 )); then
          tip "No git repositories in this folder. Pass the one that holds your projects."
          print
          exit 0
        fi
        plural $found repo
        footer "$REPLY · $dirty with changes · $unsynced not in sync with upstream"
        """#),

        ToolboxScript(.git, "git-sync-all.sh", #"""
        #!/bin/zsh
        # @name: Sync All Repos
        # @description: Fetches every repo in a folder and fast-forwards the clean ones; never touches local changes
        # @args: [folder]  (default: your code folder: ~/Code, ~/Developer, ~/Projects, ~/dev, ~/src, ~/repos or ~/workspace)

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Sync All Repos"
        \#(ToolboxSnippets.repoRoot)
        note "${root/#$HOME/~}"
        print

        pulled=0 current=0 skipped=0 failed=0

        # report <ok|warn|bad|item> <repo> <what happened>, with the names lined up.
        report() {
          clip "$2" 34; pad "$REPLY" 34
          $1 "$REPLY ${DIM}$3$RESET"
        }

        for gitdir in \#(ToolboxSnippets.gitDirs); do
          repo="${gitdir:h}"
          name="${repo#$root/}"
          if ! git -C "$repo" fetch --quiet --prune 2>/dev/null; then
            report bad "$name" "fetch failed"; (( failed++ )); continue
          fi
          if ! git -C "$repo" rev-parse --abbrev-ref '@{upstream}' >/dev/null 2>&1; then
            report item "$name" "no upstream branch"; (( skipped++ )); continue
          fi
          if [[ -n "$(git -C "$repo" status --porcelain --untracked-files=no)" ]]; then
            report warn "$name" "has local changes, so it was left alone"; (( skipped++ )); continue
          fi
          behind=$(git -C "$repo" rev-list --count 'HEAD..@{upstream}')
          if (( behind == 0 )); then
            report ok "$name" "up to date"; (( current++ ))
          elif git -C "$repo" merge --ff-only --quiet '@{upstream}' 2>/dev/null; then
            report ok "$name" "pulled $behind commit$( (( behind == 1 )) || print -n s)"; (( pulled++ ))
          else
            report bad "$name" "has diverged from upstream: pull it by hand"; (( failed++ ))
          fi
        done

        print
        footer "$pulled pulled · $current up to date · $skipped skipped · $failed need a look"
        """#),

        ToolboxScript(.git, "git-recent-branches.sh", #"""
        #!/bin/zsh
        # @name: Recent Branches
        # @description: Local branches by latest commit, with age, author and subject
        # @args: <repo folder> [count]

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Recent Branches"
        repo="${1:-}"
        count="${2:-15}"
        [[ -n "$repo" ]] || usage "Which repo? Pass its folder, and optionally how many branches." "e.g. ~/Code/my-app 20"
        [[ "$count" == <1-1000> ]] || usage "The count must be a number from 1 to 1000."
        git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || fail "${repo/#$HOME/~} isn't a git repository."

        note "${repo/#$HOME/~}"
        print
        git -C "$repo" for-each-ref --sort=-committerdate --count="$count" \
          --format='%(HEAD)%09%(refname:short)%09%(committerdate:relative)%09%(authorname)%09%(contents:subject)' refs/heads \
          | while IFS=$'\t' read -r head name when author subject; do
              if [[ "$head" == '*' ]]; then mark="$GREEN●$RESET"; else mark="$DIM·$RESET"; fi
              clip "$name" 30; name=$REPLY
              clip "$author" 16; author=$REPLY
              clip "$subject" 44
              printf '   %s  %s%-30s%s %-15s %-16s %s%s%s\n' "$mark" "$BOLD" "$name" "$RESET" "$when" "$author" "$DIM" "$REPLY" "$RESET"
            done
        print
        footer "Newest first · ● is the branch you're on"
        """#),

        ToolboxScript(.git, "git-standup.sh", #"""
        #!/bin/zsh
        # @name: Standup Report
        # @description: Your commits across every repo since yesterday (since Friday on a Monday)
        # @args: [folder] [days]

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "Standup Report"
        \#(ToolboxSnippets.repoRoot)
        days="${2:-}"
        if [[ -z "$days" ]]; then
          if [[ $(date +%u) == 1 ]]; then days=3; else days=1; fi
        fi
        [[ "$days" == <1-365> ]] || usage "Days must be a number from 1 to 365."

        since="$(date -v-${days}d +%Y-%m-%d) 00:00"
        note "Your commits since $(date -v-${days}d '+%A %e %B') · ${root/#$HOME/~}"
        commits=0 active=0 repos=0
        for gitdir in \#(ToolboxSnippets.gitDirs); do
          repo="${gitdir:h}"
          (( repos++ ))
          # Per repo: work and personal repos often use different emails.
          email=$(git -C "$repo" config user.email)
          log=$(git -C "$repo" log --all --no-merges ${email:+--author=$email} --since="$since" \
            --format='%h%x09%s%x09%ar' 2>/dev/null)
          [[ -n "$log" ]] || continue
          (( active++ ))
          section "${repo#$root/}"
          for line in ${(f)log}; do
            IFS=$'\t' read -r hash subject when <<< "$line"
            clip "$subject" 54
            printf '   %s%s%s  %-54s %s%s%s\n' "$AMBER" "$hash" "$RESET" "$REPLY" "$DIM" "$when" "$RESET"
            (( commits++ ))
          done
        done

        print
        plural $repos repo; searched=$REPLY
        if (( commits == 0 )); then
          tip "No commits of yours in the last $days day(s)."
          print
          footer "Looked in $searched"
        else
          plural $commits commit; found=$REPLY
          plural $active repo
          footer "$found in $REPLY · searched $searched"
        fi
        """#),

        ToolboxScript(.git, "git-open-remote.sh", #"""
        #!/bin/zsh
        # @name: Open Repo in Browser
        # @description: Opens the origin remote (GitHub, GitLab…) at the current branch
        # @args: <repo folder>

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Open Repo in Browser"
        repo="${1:-}"
        [[ -n "$repo" ]] || usage "Which repo? Pass its folder." "e.g. ~/Code/my-app"
        url=$(git -C "$repo" remote get-url origin 2>/dev/null) \
          || fail "No 'origin' remote in ${repo/#$HOME/~}." "Add one with: git remote add origin <url>"
        branch=$(git -C "$repo" symbolic-ref --short -q HEAD)

        url=${url%.git}
        if [[ $url == git@* ]]; then url="https://${${url#git@}/://}"; fi
        if [[ $url == ssh://* ]]; then url="https://${${url#ssh://}#*@}"; fi
        # Never print a token embedded in an https remote.
        if [[ $url == https://*@* ]]; then url="https://${url#https://*@}"; fi
        if [[ -n "$branch" ]]; then url="$url/tree/$branch"; fi

        kv Repo "${repo/#$HOME/~}"
        kv Branch "${branch:-detached HEAD}"
        kv Address "$url"
        open "$url" || fail "Couldn't open $url"
        print
        footer "Opened in your default browser"
        """#),

        ToolboxScript(.git, "git-stale-branches.sh", #"""
        #!/bin/zsh
        # @name: Stale Branches
        # @description: Local branches that are merged or whose remote is gone, in one repo or every repo in a folder; read-only, it never deletes anything
        # @args: [repo, or folder of repos]  (default: your code folder: ~/Code, ~/Developer, ~/Projects, ~/dev, ~/src, ~/repos or ~/workspace)

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "Stale Branches"
        \#(ToolboxSnippets.repoRoot)

        total=0 repos=0

        # report <repo>: lists the branches nobody needs any more.
        report() {
          local repo="$1" default="" current candidate branch
          local -a merged gone protected all candidates
          (( repos++ ))
          git -C "$repo" fetch --prune --quiet 2>/dev/null || warn "${repo:t}  ${DIM}couldn't fetch, so local refs were used$RESET"
          default=$(git -C "$repo" symbolic-ref --short -q refs/remotes/origin/HEAD 2>/dev/null)
          if [[ -z "$default" ]]; then
            for candidate in main master develop; do
              if git -C "$repo" show-ref --verify --quiet "refs/heads/$candidate"; then default=$candidate; break; fi
            done
          fi
          if [[ -z "$default" ]]; then
            warn "${repo:t}  ${DIM}no default branch found, so it was skipped$RESET"
            return 0
          fi
          current=$(git -C "$repo" symbolic-ref --short -q HEAD)
          merged=(${(f)"$(git -C "$repo" branch --format='%(refname:short)' --merged "$default")"})
          gone=(${(f)"$(git -C "$repo" for-each-ref --format='%(refname:short) %(upstream:track)' refs/heads | awk '$2 == "[gone]" { print $1 }')"})
          protected=(main master develop dev "$current" "${default#origin/}")
          all=(${(u)merged} ${(u)gone})
          candidates=(${${(u)all}:|protected})
          (( ${#candidates} )) || return 0

          section "${repo/#$HOME/~}"
          note "merged into $default, or the remote branch is gone"
          for branch in $candidates; do item "$branch"; done
          (( total += ${#candidates} ))
          return 0
        }

        if git -C "$root" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
          report "$(git -C "$root" rev-parse --show-toplevel)"
        else
          for gitdir in \#(ToolboxSnippets.gitDirs); do
            report "${gitdir:h}"
          done
        fi

        print
        plural $repos repo; checked=$REPLY
        found="$total branch"; (( total == 1 )) || found+="es"
        if (( total == 0 )); then
          ok "Nothing stale: every branch is still in use."
          print
          footer "Checked $checked"
        else
          footer "$found in $checked · read-only: remove one yourself with git branch -d <name>"
        fi
        """#),
    ]
}
