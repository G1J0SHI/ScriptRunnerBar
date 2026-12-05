// swiftlint:disable file_length
// One file per category on purpose: it is script text, not logic, and keeping a category together is the point.

extension ToolboxCatalog {
    static let git: [ToolboxSource] = [
        // MARK: - Repositories

        ToolboxSource("git-dashboard.sh", #"""
        #!/bin/zsh
        # @name: Git Dashboard
        # @description: Branch, uncommitted changes and ahead/behind for every repo in a folder
        # @arg folder?: folder -- The folder that holds your repos (default: your code folder, like ~/Code)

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

        ToolboxSource("git-sync-all.sh", #"""
        #!/bin/zsh
        # @name: Sync All Repos
        # @description: Fetches every repo in a folder and fast-forwards the clean ones; never touches local changes
        # @arg folder?: folder -- The folder that holds your repos (default: your code folder, like ~/Code)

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

        ToolboxSource("git-recent-branches.sh", #"""
        #!/bin/zsh
        # @name: Recent Branches
        # @description: Local branches by latest commit, with age, author and subject
        # @arg repo: repo -- The repository
        # @arg count?: number = 15 -- How many branches to list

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

        ToolboxSource("git-stale-branches.sh", #"""
        #!/bin/zsh
        # @name: Stale Branches
        # @description: Local branches that are merged or whose remote is gone, in one repo or every repo in a folder; read-only, it never deletes anything
        # @arg folder?: folder -- One repo, or a folder of repos (default: your code folder, like ~/Code)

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

        ToolboxSource("git-open-remote.sh", #"""
        #!/bin/zsh
        # @name: Open Repo in Browser
        # @description: Opens the origin remote (GitHub, GitLab…) at the current branch
        # @arg repo: repo -- The repository to open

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

        ToolboxSource("git-identity.sh", #"""
        #!/bin/zsh
        # @name: Git Identity Audit
        # @description: The name and email each repository will commit with and where that setting comes from, so work commits don't go out under a personal address
        # @arg root?: folder -- The folder that holds your projects (default: ~/Code and similar)

        \#(ToolboxSnippets.ui)

        header "Git Identity Audit"
        \#(ToolboxSnippets.repoRoot)
        note "${root/#$HOME/~}"

        typeset -A email_count
        found=0 missing=0

        section "Repositories"
        for gitdir in \#(ToolboxSnippets.gitDirs); do
          repo=${gitdir:h}
          found=$(( found + 1 ))
          email=$(git -C "$repo" config user.email 2>/dev/null)
          author=$(git -C "$repo" config user.name 2>/dev/null)
          origin=$(git -C "$repo" config --show-origin --get user.email 2>/dev/null | cut -f1)
          case $origin in
            file:.git/config|file:*/.git/config) where="this repo" ;;
            file:*/.gitconfig|file:*/.config/git/config) where="global" ;;
            file:*) where="from ${${origin#file:}/#$HOME/~}" ;;
            *) where="" ;;
          esac
          clip "${repo#$root/}" 32; pad "$REPLY" 32
          if [[ -z $email ]]; then
            bad "$REPLY ${DIM}no email set${RESET}"; missing=$(( missing + 1 ))
          else
            email_count[$email]=$(( ${email_count[$email]:-0} + 1 ))
            ok "$REPLY $email ${DIM}(${author:-no name}${where:+, $where})${RESET}"
          fi
        done
        (( found )) || fail "No repositories found under ${root/#$HOME/~}." "Pass the folder that holds your projects."

        section "Addresses in use"
        for email in ${(ko)email_count}; do
          (( email_count[$email] == 1 )) && noun=repo || noun=repos
          item "$email  ${DIM}${email_count[$email]} $noun${RESET}"
        done

        print
        if (( missing )); then
          warn "$missing without an email: git will refuse to commit, or guess from your hostname"
        fi
        if (( ${#email_count} > 1 )); then
          tip "More than one address is in use. That is right if it is deliberate (work and personal)"
        else
          ok "One address everywhere"
        fi
        footer "To use another address in one folder only: an includeIf block in ~/.gitconfig"
        """#),

        // MARK: - History

        ToolboxSource("git-standup.sh", #"""
        #!/bin/zsh
        # @name: Standup Report
        # @description: Your commits across every repo since yesterday (since Friday on a Monday)
        # @arg folder?: folder -- The folder that holds your repos (default: your code folder, like ~/Code)
        # @arg days?: number -- How many days back (default: 1, or 3 on a Monday)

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

        ToolboxSource("git-changelog.sh", #"""
        #!/bin/zsh
        # @name: Changelog from Git
        # @description: Release notes from your commits since the last tag, grouped by feat, fix and so on, as Markdown. Copied to the clipboard
        # @arg project: repo -- The project to summarise
        # @arg since?: text -- A tag or commit to start from (default: the latest tag)

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "Changelog from Git"
        \#(ToolboxSnippets.projectFolder)
        git -C "$project" rev-parse --is-inside-work-tree >/dev/null 2>&1 || fail "${project/#$HOME/~} isn't a git repository."

        since="${2:-}"
        [[ -n "$since" ]] || since=$(git -C "$project" describe --tags --abbrev=0 2>/dev/null)
        if [[ -n "$since" ]]; then
          git -C "$project" rev-parse --verify --quiet "$since^{commit}" >/dev/null || fail "Unknown tag or commit: $since"
          range=("$since..HEAD"); label="since $since"
        else
          range=(-100 HEAD); label="last 100 commits (no tags yet)"
        fi
        note "${project/#$HOME/~} · $label"

        subjects=("${(@f)$(git -C "$project" log --no-merges --pretty=format:'%s' $range 2>/dev/null)}")
        subjects=(${subjects:#})
        (( $#subjects )) || { print; ok "No commits $label."; print; exit 0; }

        typeset -A groups
        order=(Features Fixes Performance Refactoring Documentation Tests Maintenance "Other changes")
        for subject in $subjects; do
          group="Other changes" text=$subject
          if [[ $subject =~ '^([a-z]+)(\([^)]*\))?(!)?:[[:space:]]*(.*)$' ]]; then
            text=$match[4]
            case $match[1] in
              feat) group=Features ;;
              fix) group=Fixes ;;
              perf) group=Performance ;;
              refactor) group=Refactoring ;;
              docs) group=Documentation ;;
              test|tests) group=Tests ;;
              build|ci|chore|style|revert) group=Maintenance ;;
              *) text=$subject ;;
            esac
          fi
          groups[$group]+="- $text"$'\n'
        done

        markdown="## Changes $label"$'\n'
        for group in $order; do
          [[ -n "${groups[$group]:-}" ]] && markdown+=$'\n'"### $group"$'\n'"${groups[$group]}"
        done

        print -rn -- "$markdown" | pbcopy
        print
        print -r -- "$markdown" | sed 's/^/   /'
        plural $#subjects commit
        footer "$REPLY · copied to the clipboard as Markdown"
        """#),

        ToolboxSource("git-reflog.sh", #"""
        #!/bin/zsh
        # @name: Git Reflog
        # @description: What HEAD did lately, newest first, with how to get back to any of it. The answer to "I just lost my commits"
        # @arg project: repo -- The repository to look in
        # @arg count?: number = 15 -- How many entries to show

        \#(ToolboxSnippets.ui)

        header "Git Reflog"
        \#(ToolboxSnippets.projectFolder)
        git -C "$project" rev-parse --git-dir >/dev/null 2>&1 || fail "Not a git repository: ${project/#$HOME/~}"
        count=${2:-15}
        [[ $count == <1-200> ]] || usage "The count must be a number from 1 to 200."
        note "${project/#$HOME/~}"

        entries=(${(f)"$(git -C "$project" reflog -n $count --format='%h%x09%gs%x09%cr' 2>/dev/null)"})
        (( $#entries )) || fail "This repository has no history yet."

        section "Newest first"
        index=0 risky=0
        for entry in $entries; do
          fields=("${(@ps:\t:)entry}")
          colour=$DIM
          case $fields[2] in
            reset:*|rebase*|"commit (amend)"*) colour=$AMBER; risky=$(( risky + 1 )) ;;
            checkout:*|merge*|pull*) colour=$CYAN ;;
            commit*) colour=$GREEN ;;
          esac
          clip "$fields[2]" 54
          print -r -- "   ${DIM}$(printf '%-9s' "HEAD@{$index}")$RESET $CYAN$fields[1]$RESET  $colour$REPLY$RESET  ${DIM}$fields[3]$RESET"
          index=$(( index + 1 ))
        done

        print
        (( risky )) && warn "$risky of these rewrote history (amber), so what they replaced is still reachable below"
        tip "To get something back without disturbing anything: git switch -c rescue HEAD@{N}"
        footer "Entries expire after about 90 days; the position numbers shift with every new move"
        """#),

        ToolboxSource("git-experts.sh", #"""
        #!/bin/zsh
        # @name: Who Knows This Code
        # @description: Who has worked on a file or folder the most and the most recently, and which files change most, so you know whom to ask or to add as a reviewer
        # @arg project: repo -- The repository
        # @arg path?: text -- A file or folder inside it (default: all of it)
        # @arg since?: text = 2 years -- How far back: 6 months, 2 years, or a date like 2025-01-01

        \#(ToolboxSnippets.ui)

        header "Who Knows This Code"
        \#(ToolboxSnippets.projectFolder)
        git -C "$project" rev-parse --git-dir >/dev/null 2>&1 || fail "Not a git repository: ${project/#$HOME/~}"
        target=${2:-.}
        [[ -e $project/$target ]] || fail "Not in the repository: $target"
        since=${3:-2 years}
        [[ $since == <->\ * ]] && since="$since ago"
        where=""; [[ $target != . ]] && where=" › $target"
        note "${project/#$HOME/~}$where  ${DIM}since $since$RESET"

        authors=(${(f)"$(git -C "$project" shortlog -sne --no-merges --since="$since" HEAD -- "$target" 2>/dev/null)"})
        (( $#authors )) || fail "No commits touch $target since $since." "Try a longer time, like 5 years."
        total=0
        for line in $authors; do total=$(( total + ${${line## #}%%$'\t'*} )); done

        section "Most commits"
        for line in $authors[1,8]; do
          count=${${line## #}%%$'\t'*} who=${line#*$'\t'}
          email=${${who##*<}%>}
          last=$(git -C "$project" log -1 --no-merges --format=%cr --author="<$email>" -- "$target" 2>/dev/null)
          clip "${who% <*}" 26; pad "$REPLY" 26
          item "$REPLY $(printf '%4d' $count) ${DIM}commits · $(( count * 100 / total )) % · last $last$RESET"
        done

        recent=(${(f)"$(git -C "$project" shortlog -sn --no-merges --since="90 days ago" HEAD -- "$target" 2>/dev/null)"})
        section "Lately ${DIM}(90 days)$RESET"
        if (( $#recent )); then
          for line in $recent[1,5]; do item "${line#*$'\t'} ${DIM}${${line## #}%%$'\t'*} commits$RESET"; done
        else
          note "Nobody has touched it in 90 days"
        fi

        if [[ -d $project/$target ]]; then
          section "Changed most"
          git -C "$project" log --no-merges --since="$since" --name-only --format= -- "$target" 2>/dev/null \
            | grep -v '^$' | sort | uniq -c | sort -rn | head -8 \
            | while read -r changes file; do item "$file ${DIM}$changes changes$RESET"; done
        fi

        print
        top=${${authors[1]## #}%%$'\t'*}
        if (( $#authors == 1 )); then
          warn "Only one person has worked on this: if they're away, nobody else knows it"
        elif (( top * 100 / total >= 80 )); then
          warn "${${authors[1]#*$'\t'}% <*} wrote $(( top * 100 / total )) % of it; worth sharing that knowledge"
        else
          ok "Knowledge is spread across $#authors people"
        fi
        footer "Merges are left out. Counts are commits, not lines"
        """#),

        ToolboxSource("git-large-files.sh", #"""
        #!/bin/zsh
        # @name: Largest Files in Git History
        # @description: The 15 biggest files ever committed, even ones deleted since. Where a repo's size went
        # @arg project: repo -- The repository to inspect

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "Largest Files in Git History"
        \#(ToolboxSnippets.projectFolder)
        git -C "$project" rev-parse --is-inside-work-tree >/dev/null 2>&1 || fail "${project/#$HOME/~} isn't a git repository."
        note "${project/#$HOME/~} · searching every commit, which can take a while on a big repo"

        rows=("${(@f)$(git -C "$project" rev-list --objects --all 2>/dev/null \
          | git -C "$project" cat-file --batch-check='%(objecttype) %(objectname) %(objectsize) %(rest)' 2>/dev/null \
          | awk '$1 == "blob" && $4 != ""' | sort -k3 -n -r | head -15)}")
        rows=(${rows:#})
        (( $#rows )) || fail "No files found in the history."

        current=("${(@f)$(git -C "$project" ls-files 2>/dev/null)}")
        section "Biggest blobs"
        for row in $rows; do
          parts=(${=row})
          size=${parts[3]} file=${parts[4,-1]}
          human_bytes $size; amount=$REPLY
          if (( ${current[(Ie)$file]} )); then marker="$DIM still in the project$RESET"; else marker="${AMBER}deleted, still in history$RESET"; fi
          clip "$file" 52
          printf '   %s%9s%s  %-52s %s\n' "$BOLD" "$amount" "$RESET" "$REPLY" "$marker"
        done

        print
        size=$(du -sh "$project/.git" 2>/dev/null | cut -f1)
        footer "The .git folder is ${size:-of unknown size}"
        """#),

        ToolboxSource("gh-prs.sh", #"""
        #!/bin/zsh
        # @name: My Pull Requests
        # @description: Your open pull requests and the ones waiting for your review, across every repo, using the GitHub CLI

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "My Pull Requests"
        command -v gh >/dev/null 2>&1 || fail_with 69 "This needs the GitHub CLI (gh)." "Install it with: brew install gh"
        gh auth status >/dev/null 2>&1 || fail_with 69 "gh isn't signed in." "Run: gh auth login"

        # list_prs <title> <filter>: a row per pull request, with its link underneath.
        list_prs() {
          local title=$1 filter=$2
          local -a rows=("${(@f)$(gh search prs "$filter" --state=open --limit 30 \
            --json repository,number,title,url,updatedAt \
            --jq '.[] | [.repository.nameWithOwner, (.number|tostring), .title, .url, .updatedAt[0:10]] | join("\u001f")' 2>/dev/null)}")
          rows=(${rows:#})
          section "$title"
          if (( $#rows == 0 )); then note "none"; return; fi
          local row; local -a parts
          for row in $rows; do
            parts=("${(@ps:\x1f:)row}")
            clip "${parts[3]}" 60
            printf '   %s●%s  %s%s#%s%s  %s  %s%s%s\n' "$GREEN" "$RESET" "$BOLD" "${parts[1]}" "${parts[2]}" "$RESET" "$REPLY" "$DIM" "${parts[5]}" "$RESET"
            detail_line "${parts[4]}"
          done
          total=$(( total + $#rows ))
        }

        total=0
        list_prs "Opened by you" "--author=@me"
        list_prs "Waiting for your review" "--review-requested=@me"

        print
        plural $total "pull request"
        footer "$REPLY open"
        """#),

        ToolboxSource("gh-ci-status.sh", #"""
        #!/bin/zsh
        # @name: CI Status
        # @description: The latest GitHub Actions runs for a project: passed, failed or still going, with links
        # @arg project: repo -- The project to check

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "CI Status"
        \#(ToolboxSnippets.projectFolder)
        command -v gh >/dev/null 2>&1 || fail_with 69 "This needs the GitHub CLI (gh)." "Install it with: brew install gh"
        cd "$project" || fail "Can't open ${project/#$HOME/~}."
        note "${project/#$HOME/~}"

        rows=("${(@f)$(gh run list --limit 10 --json status,conclusion,name,headBranch,displayTitle,url \
          --jq '.[] | [.status, .conclusion, .name, .headBranch, .displayTitle, .url] | join("\u001f")' 2>&1)}")
        rows=(${rows:#})
        (( $#rows )) || fail "No workflow runs found." "Is this a GitHub repository that uses Actions, and are you signed in (gh auth login)?"
        # An error from gh comes back as one line without the separator.
        [[ ${rows[1]} == *$'\x1f'* ]] || fail "gh said: ${rows[1]}"

        passed=0 failed=0 going=0
        print
        for row in $rows; do
          parts=("${(@ps:\x1f:)row}")
          case "${parts[1]}:${parts[2]}" in
            completed:success) colour=$GREEN; (( passed++ )) ;;
            completed:failure|completed:timed_out|completed:startup_failure) colour=$RED; (( failed++ )) ;;
            completed:*) colour=$DIM ;;
            *) colour=$AMBER; (( going++ )) ;;
          esac
          clip "${parts[5]}" 44
          printf '   %s●%s  %-22s %s%-18s%s %s\n' "$colour" "$RESET" "${parts[3]}" "$DIM" "${parts[4]}" "$RESET" "$REPLY"
          detail_line "${parts[6]}"
        done

        print
        footer "${passed} passed · ${failed} failed · ${going} in progress"
        """#),

        ToolboxSource("git-undo-commit.sh", #"""
        #!/bin/zsh
        # @name: Undo Last Commit
        # @description: Takes back the last commit but keeps every change in it staged, ready to fix and commit again; refuses once the commit has been pushed
        # @arg project: repo -- The repository

        \#(ToolboxSnippets.ui)

        header "Undo Last Commit"
        \#(ToolboxSnippets.projectFolder)
        git -C "$project" rev-parse --git-dir >/dev/null 2>&1 || fail "Not a git repository: ${project/#$HOME/~}"
        git -C "$project" rev-parse --verify -q HEAD >/dev/null || fail "This repository has no commits yet."
        git -C "$project" rev-parse --verify -q 'HEAD~1' >/dev/null || fail "This is the first commit, so there's nothing before it to go back to."
        for marker in MERGE_HEAD rebase-merge rebase-apply CHERRY_PICK_HEAD REVERT_HEAD; do
          [[ -e $(git -C "$project" rev-parse --path-format=absolute --git-path $marker) ]] \
            && fail "A merge, rebase or cherry-pick is in progress." "Finish or abort it first."
        done
        branch=$(git -C "$project" symbolic-ref --short -q HEAD)
        [[ -n $branch ]] || fail "HEAD is detached, so there's no branch to take the commit off." "Switch to a branch first."

        pushed_to=$(git -C "$project" for-each-ref --contains HEAD --format='%(refname:short)' refs/remotes 2>/dev/null | head -1)
        note "${project/#$HOME/~}  ·  $branch"
        section "The last commit"
        kv Commit "$(git -C "$project" log -1 --format='%h  %s')"
        kv Author "$(git -C "$project" log -1 --format='%an, %cr')"
        kv Changes "$(git -C "$project" diff --shortstat 'HEAD~1' HEAD | sed 's/^ *//')"
        print
        [[ -z $pushed_to ]] || fail "It's already on $pushed_to, so undoing it here would rewrite shared history." \
          "To take it back safely, add a commit that reverses it: git revert HEAD"

        git -C "$project" reset -q --soft 'HEAD~1' || fail "Git couldn't undo it."
        ok "Undone. Its changes are staged and your files are untouched"
        kv Now "$(git -C "$project" log -1 --format='%h  %s')"
        print
        tip "Commit again with the same message: git commit -C ORIG_HEAD"
        footer "Changed your mind? git reset --soft ORIG_HEAD puts the commit back"
        """#),

        ToolboxSource("git-worktrees.sh", #"""
        #!/bin/zsh
        # @name: Git Worktrees
        # @description: A repository's worktrees with their branch, changes and last commit, or a new one beside it for a branch, to work on two branches at once
        # @arg project: repo -- The repository
        # @arg branch?: text -- Make a worktree for this branch: an existing one, or a new one from the current commit

        \#(ToolboxSnippets.ui)

        header "Git Worktrees"
        \#(ToolboxSnippets.projectFolder)
        git -C "$project" rev-parse --git-dir >/dev/null 2>&1 || fail "Not a git repository: ${project/#$HOME/~}"
        main=$(git -C "$project" rev-parse --path-format=absolute --git-common-dir)
        main=${main:h}
        branch=${2:-}

        if [[ -n $branch ]]; then
          git check-ref-format --branch "$branch" >/dev/null 2>&1 || usage "'$branch' can't be a branch name."
          dest="${main:h}/${main:t}-${branch//\//-}"
          [[ -e $dest ]] && fail "${dest/#$HOME/~} already exists." "Move it away, or pick another branch."
          if git -C "$project" show-ref --verify -q "refs/heads/$branch"; then
            result=$(git -C "$project" worktree add "$dest" "$branch" 2>&1)
          elif git -C "$project" show-ref --verify -q "refs/remotes/origin/$branch"; then
            result=$(git -C "$project" worktree add --track -b "$branch" "$dest" "origin/$branch" 2>&1)
          else
            result=$(git -C "$project" worktree add -b "$branch" "$dest" 2>&1)
          fi
          (( $? == 0 )) || fail "Git couldn't make the worktree." "${${(f)result}[-1]}"
          ok "Made ${dest/#$HOME/~} on $branch"
        fi

        section "Worktrees"
        worktree="" ref="" commit="" count=0 gone=0
        show_worktree() {
          [[ -n $worktree ]] || return 0
          count=$(( count + 1 ))
          local label=${ref#refs/heads/}
          [[ -n $label ]] || label="detached at ${commit[1,7]}"
          if [[ ! -d $worktree ]]; then
            gone=$(( gone + 1 ))
            warn "$label  ${DIM}${worktree/#$HOME/~} is gone$RESET"
            return 0
          fi
          local changed=$(git -C "$worktree" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
          local state="${GREEN}clean$RESET"
          (( changed )) && state="${AMBER}$changed changed$RESET"
          local where=${worktree/#$HOME/~}
          [[ $worktree == "$main" ]] && where+=" (main)"
          pad "$label" 26
          print -r -- "   $CYAN$REPLY$RESET $state  ${DIM}$(git -C "$worktree" log -1 --format=%cr 2>/dev/null) · $where$RESET"
        }
        while IFS= read -r line; do
          case $line in
            "worktree "*) show_worktree; worktree=${line#worktree } ref="" commit="" ;;
            "HEAD "*) commit=${line#HEAD } ;;
            "branch "*) ref=${line#branch } ;;
          esac
        done < <(git -C "$project" worktree list --porcelain)
        show_worktree

        print
        (( gone )) && warn "$gone of them point at folders that are gone; git worktree prune forgets them"
        (( count > 1 )) || tip "Give a branch to make a second worktree beside this one"
        footer "Done with one? git worktree remove <folder> refuses while it has changes"
        """#),
    ]
}
