extension ToolboxCatalog {
    /// How this Mac is doing, what fills it up, and the settings worth a shortcut.
    static let system: [ToolboxScript] = [
        ToolboxScript(.system, "mac-health.sh", #"""
        #!/bin/zsh
        # @name: Mac Health
        # @description: One screen of CPU, memory, disk, battery and uptime, plus the busiest apps. Exits 0 healthy, 1 warning, 2 trouble. No arguments.

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)
        \#(ToolboxSnippets.macFacts)

        worst=3  # the lowest level shown, which sets the exit code

        # gauge_row that also remembers the worst level for the exit code.
        health_row() {
          gauge_row "$@"
          (( $4 < worst )) && worst=$4
        }

        check_cpu() {
          local idle=$(top -l 2 -n 0 -s 1 | awk '/CPU usage/ {v = $7} END {sub(/%/, "", v); print v}')
          local used=$(( 100 - ${idle:-100} )) cores=$(sysctl -n hw.ncpu)
          local -a load=(${=$(sysctl -n vm.loadavg)})
          local detail="load ${load[2]} on $cores cores" level
          grade down $used 95 80 50; level=$REPLY

          # pmset reports a speed limit only while the Mac is throttling.
          local limit=$(pmset -g therm 2>/dev/null | awk -F'= *' '/CPU_Speed_Limit/ {print $2}')
          if [[ -n $limit ]] && (( limit < 100 )); then
            detail+=" · throttled to $limit%"
            (( level > 1 )) && level=1
          fi
          health_row ▣ CPU $used $level "$detail"
        }

        check_memory() {
          memory_read; memory_level
          local level=$REPLY gib=$(( 1024.0 ** 3 )) detail
          local -A pressures=(1 normal 2 warning 4 critical)
          printf -v detail '%.1f of %.0f GB in use · pressure %s' \
            $(( memory[total] * memory[used_pct] / 100.0 / gib )) $(( memory[total] / gib )) "${pressures[${memory[pressure]}]:-unknown}"
          health_row ▤ Memory ${memory[used_pct]} $level "$detail"
        }

        check_disk() {
          disk_read
          local total=$reply[1] avail=$reply[2]
          local used=$(( (total - avail) * 100.0 / total ))
          disk_level $used; local level=$REPLY
          human_bytes $avail; local free_text=$REPLY
          human_bytes $total
          health_row ◫ Disk $used $level "$free_text free of $REPLY"
        }

        check_battery() {
          battery_read || return 0
          local detail="${battery[state]} · ${battery[cycles]:-?} cycles" level=3
          if [[ -n ${battery[health]} ]]; then
            health_level ${battery[health]}; level=$REPLY
            detail="health ${battery[health]}% · $detail"
          fi
          charge_level; (( REPLY < level )) && level=$REPLY
          health_row ▮ Battery ${battery[charge]} $level "$detail"
        }

        check_uptime() {
          boot_time; local boot=$REPLY since=$(( EPOCHSECONDS - REPLY ))
          duration $since; local up=$REPLY
          strftime -s REPLY '%a %b %e, %H:%M' $boot
          local hint="restarted $REPLY"
          (( since > 14 * 86400 )) && hint+=" · a restart would not hurt"
          grad_at 1 2 "$GRAD_COOL"
          row "$REPLY" ◷ Uptime "" "$up" "$DIM$hint$RESET"
        }

        # Top $1 processes, sorted by ps flag $2: -r by CPU (bar = share of one
        # core), -m by memory (bar = share of the biggest, which comes first).
        busiest() {
          local -a lines=("${(@f)$(ps -Aceo pcpu=,rss=,comm= $2 | head -$1)}")
          local line cpu rss name value frac top_rss=0
          for line in $lines; do
            read -r cpu rss name <<< "$line"
            if [[ $2 == -r ]]; then
              frac=$(( cpu / 100.0 )); printf -v value '%.1f %%' $cpu
            else
              (( top_rss )) || top_rss=$rss
              frac=$(( rss * 1.0 / top_rss )); human_bytes $(( rss * 1024 )); value=$REPLY
            fi
            bar $frac 12 "$GRAD_WARM"
            printf '   %10s  %s  %s\n' "$value" "$REPLY" "${name[1,40]}"
          done
        }

        header "Mac Health"
        check_cpu
        check_memory
        check_disk
        check_battery
        check_uptime
        section "Busiest right now"
        busiest 4 -r
        section "Most memory"
        busiest 4 -m
        print
        model_name
        footer "$REPLY · macOS $(sw_vers -productVersion) · $(hostname -s)"

        # Monitor convention: 0 ok, 1 warning, 2 failing.
        (( worst == 0 )) && exit 2
        (( worst == 1 )) && exit 1
        exit 0
        """#),

        ToolboxScript(.system, "storage.sh", #"""
        #!/bin/zsh
        # @name: Storage
        # @description: Where your space went: every drive with free space, then your home folder broken down by size, plus Trash and Time Machine snapshots. The first run may ask for access to Desktop, Documents and Downloads. Takes a few seconds to a minute. No arguments.

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)
        \#(ToolboxSnippets.macFacts)

        readonly SHOW_FOLDERS=12

        # "/" plus every mounted drive under /Volumes, one mount point per line.
        mounts() {
          print -r -- /
          df -kP 2>/dev/null | awk 'NR > 1 { m = $6; for (i = 7; i <= NF; i++) m = m " " $i; if (m ~ /^\/Volumes\//) print m }'
        }

        show_volume() {
          local mount=$1 info name kind location
          info=$(diskutil info "$mount" 2>/dev/null)
          name=$(awk -F': *' '/Volume Name/ {print $2; exit}' <<< "$info")
          kind=$(awk -F': *' '/File System Personality/ {print $2; exit}' <<< "$info")
          location=$(awk -F': *' '/Device Location/ {print $2; exit}' <<< "$info")
          # The startup disk's numbers live on its data volume.
          [[ $mount == / ]] && disk_read || disk_read "$mount"
          local total=$reply[1] avail=$reply[2]
          (( total > 0 )) || return 0
          local used=$(( (total - avail) * 100.0 / total ))
          disk_level $used; local level=$REPLY
          human_bytes $avail; local free_text=$REPLY
          human_bytes $total
          local -a facts=("${name:-${mount:t}}" "$free_text free of $REPLY" ${kind:+$kind} ${location:+${location:l}})
          local label=Startup
          [[ $mount == / ]] || label=Drive
          gauge_row ◫ $label $used $level "${(j: · :)facts}"
        }

        # Size in bytes of each top-level item in home, as "bytes<TAB>name" in reply.
        # Library is included by ~/*: Finder hides it, the shell does not. Dot
        # folders are grouped, since they are mostly caches from dev tools.
        # Every folder is measured at once: SSDs handle parallel reads well, and
        # the slowest folder, not the sum, sets the wait.
        du_pids=() du_dir=''

        measure_home() {
          local -a items=(~/*(/N)) hidden=(~/.*(/N)) names=() lines=()
          hidden=(${hidden:#$HOME/.Trash})
          du_dir=$(mktemp -d -t storage) || fail "Could not create a temp folder."
          local item i=0
          for item in $items; do
            (( i++ )); names[i]=${item:t}
            du -skx "$item" > "$du_dir/$i" 2>/dev/null &
            du_pids+=($!)
          done
          if (( $#hidden )); then
            (( i++ )); names[i]="Hidden folders (.cache, .npm...)"
            du -skxc $hidden 2>/dev/null | tail -1 > "$du_dir/$i" &
            du_pids+=($!)
          fi

          local -a frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
          local frame=0 pid running
          while true; do
            running=0
            for pid in $du_pids; do kill -0 $pid 2>/dev/null && (( running++ )); done
            (( running )) || break
            if (( is_tty )); then
              printf '\r\e[2K   %s%s  measuring %d of %d folders%s' "$DIM" "${frames[frame % 10 + 1]}" $(( $#du_pids - running )) $#du_pids "$RESET"
              (( frame++ ))
            fi
            zselect -t 20
          done
          wait
          (( is_tty )) && printf '\r\e[2K'

          local kb
          for (( i = 1; i <= $#names; i++ )); do
            kb=$(<"$du_dir/$i"); kb=${kb%%[[:space:]]*}
            lines+=("$(( ${kb:-0} * 1024 ))"$'\t'"${names[i]}")
          done
          reply=(${(On)lines})
        }

        # Stopping the script must not leave du processes running.
        cleanup() {
          (( $#du_pids )) && kill $du_pids 2>/dev/null
          [[ -n $du_dir ]] && rm -rf "$du_dir"
          (( is_tty )) && printf '\e[?25h'
        }

        show_home() {
          (( is_tty )) || note "⋯  measuring your home folder, this can take a minute"
          measure_home
          local -a rows=($reply)
          local total=0 entry
          for entry in $rows; do (( total += ${entry%%$'\t'*} )); done
          human_bytes $total
          section "Home folder  $DIM$REPLY$RESET"
          local largest=${rows[1]%%$'\t'*} size gauge
          (( largest > 0 )) || largest=1
          for entry in ${rows[1,$SHOW_FOLDERS]}; do
            size=${entry%%$'\t'*}
            bar $(( size * 1.0 / largest )) 18 "$GRAD_WARM"; gauge=$REPLY
            human_bytes $size
            printf '   %s%9s%s  %s  %s\n' "$BOLD" "$REPLY" "$RESET" "$gauge" "${entry#*$'\t'}"
          done
          if (( $#rows > SHOW_FOLDERS )); then
            local rest=0
            for entry in ${rows[SHOW_FOLDERS + 1,-1]}; do (( rest += ${entry%%$'\t'*} )); done
            human_bytes $rest
            printf '   %9s  %s\n' "$REPLY" "$DIM$(( $#rows - SHOW_FOLDERS )) smaller folders$RESET"
          fi
        }

        show_tips() {
          local -a tips=()
          local trash_kb=$(du -skx ~/.Trash 2>/dev/null | cut -f1)
          if (( ${trash_kb:-0} > 100 * 1024 )); then
            human_bytes $(( trash_kb * 1024 ))
            tips+=("The Trash holds $REPLY. Emptying it in Finder frees that space.")
          fi
          local snapshots=$(tmutil listlocalsnapshots / 2>/dev/null | grep -c 'com.apple')
          (( snapshots )) && tips+=("$snapshots local Time Machine snapshots. macOS deletes them by itself when space runs low.")
          local downloads_kb=$(du -skx ~/Downloads 2>/dev/null | cut -f1)
          (( ${downloads_kb:-0} > 5 * 1024 * 1024 )) && tips+=("Downloads is over 5 GB. Big Files finds the giants.")
          (( $#tips )) || return 0
          section "Worth knowing"
          local advice; for advice in $tips; do warn "$advice"; done
        }

        trap cleanup EXIT
        trap 'exit 130' INT TERM

        header "Storage"
        for mount in "${(@f)$(mounts)}"; do show_volume "$mount"; done
        show_home
        show_tips
        print
        footer "Sizes from du. Folders macOS protects count only with Full Disk Access."
        """#),

        ToolboxScript(.system, "big-files.sh", #"""
        #!/bin/zsh
        # @name: Big Files
        # @description: The largest files in your home folder, found in a second with Spotlight. Args: minimum size in MB (default 500), then an optional folder. Read-only: it never deletes anything.
        # @args: [minimum MB] [folder]  (default: 500 and your home folder)

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)
        \#(ToolboxSnippets.macFacts)
        zmodload -F zsh/stat b:zstat

        readonly LIMIT=25

        min_mb=${1:-500}
        [[ $min_mb == <1-> ]] || fail "Not a size in MB: $min_mb" "For example: 200"
        dir=${${2:-$HOME}:A}
        [[ -d $dir ]] || fail "No such folder: $dir"

        # Home as ~, and long paths cut in the middle where they matter least.
        short_path() {
          local p=${1/#$HOME/\~}
          (( ${#p} > 62 )) && p="${p[1,22]}…${p[-39,-1]}"
          REPLY=$p
        }

        typeset -a found=("${(@f)$(mdfind -onlyin "$dir" "kMDItemFSSize > $(( min_mb * 1000000 ))" 2>/dev/null)}")

        # "size<TAB>mtime<TAB>path", biggest first. Spotlight also lists bundles
        # and folders, so only plain files survive.
        typeset -a rows=()
        typeset -A stats
        for file in ${found:#}; do
          [[ -f $file ]] || continue
          zstat -H stats -- $file 2>/dev/null || continue
          rows+=("${stats[size]}"$'\t'"${stats[mtime]}"$'\t'"$file")
        done
        rows=(${(On)rows})

        header "Big Files"
        if (( ! $#rows )); then
          note "Nothing over $min_mb MB in ${dir/#$HOME/~}."
          note "If that sounds wrong, check Spotlight indexing: mdutil -s /"
          print
          exit 0
        fi

        total=0
        typeset -A kind_bytes kind_count
        for entry in $rows; do
          size=${entry%%$'\t'*}
          (( total += size ))
          kind=${category_of[${${entry##*$'\t'}:e:l}]:-Other}
          (( kind_bytes[$kind] += size, kind_count[$kind]++ ))
        done
        largest=${rows[1]%%$'\t'*}
        human_bytes $total; total_text=$REPLY
        plural $#rows file
        print -r -- "   $BOLD$REPLY$RESET over $min_mb MB in ${dir/#$HOME/~}  $DIM· $total_text in total$RESET"

        # Where the space goes, by kind of file, biggest first.
        kinds=()
        for kind in ${(k)kind_bytes}; do kinds+=("${kind_bytes[$kind]}"$'\t'"$kind"); done
        kinds=(${(On)kinds})
        section "By kind"
        for entry in $kinds; do
          kind=${entry#*$'\t'}
          bar $(( kind_bytes[$kind] * 1.0 / total )) 22 "$GRAD_WARM"; gauge=$REPLY
          human_bytes ${kind_bytes[$kind]}; size=$REPLY
          plural ${kind_count[$kind]} file
          printf '   %s  %s%9s%s  %-11s %s%s%s\n' "$gauge" "$BOLD" "$size" "$RESET" "$kind" "$DIM" "$REPLY" "$RESET"
        done
        section "Largest"

        typeset -a parts
        for entry in ${rows[1,$LIMIT]}; do
          parts=("${(@ps:\t:)entry}")
          bar $(( parts[1] * 1.0 / largest )) 14 "$GRAD_WARM"; gauge=$REPLY
          human_bytes $parts[1]; size=$REPLY
          age_text $(( EPOCHSECONDS - parts[2] )); when=$REPLY
          short_path $parts[3]
          printf '   %s%9s%s  %s  %s%6s%s  %s\n' "$BOLD" "$size" "$RESET" "$gauge" "$DIM" "$when" "$RESET" "$REPLY"
        done
        (( $#rows > LIMIT )) && { print; note "… and $(( $#rows - LIMIT )) more. Raise the minimum to narrow it down." }
        print
        footer "Read-only. Spotlight skips some system folders. Reveal one with: open -R \"path\""
        """#),

        ToolboxScript(.system, "keep-awake.sh", #"""
        #!/bin/zsh
        # @name: Keep Awake
        # @description: Keep the Mac and its display from sleeping. Arg: how long (30, 45m, 2h) or until a time of day (17:30); with none it stays awake until you stop it. Stopping the script ends it at once.
        # @args: [45m | 2h | 17:30]  (default: until you stop it)

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)
        # Count down $1 seconds under the label $2, along gradient $3. With $1 = 0
        # it counts up until stopped. A terminal gets a live line; elsewhere a note
        # every $4 seconds (default 300).
        countdown() {
          local total=$1 label=$2 gradient=$3 every=${4:-300}
          local start=$EPOCHSECONDS next_note=$every frame=0 elapsed left gauge time_text
          local -a frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
          (( is_tty )) && printf '\e[?25l'
          while (( (elapsed = EPOCHSECONDS - start) < total || total == 0 )); do
            left=$(( total - elapsed ))
            if (( is_tty )); then
              if (( total )); then
                bar $(( elapsed * 1.0 / total )) 34 "$gradient"; gauge=$REPLY
                clock $left; REPLY="$BOLD$REPLY$RESET left"
              else
                gauge=''; clock $elapsed; REPLY="$BOLD$REPLY$RESET so far"
              fi
              time_text=$REPLY
              grad_at $(( frame % 10 + 1 )) 10 "$GRAD_TITLE"
              printf '\r\e[2K   %s%s%s  %-14s %s  %s' "$REPLY" "${frames[frame % 10 + 1]}" "$RESET" "$label" "$gauge" "$time_text"
              (( frame++ ))
              zselect -t 25
            else
              if (( elapsed >= next_note )); then
                if (( total )); then clock $left; note "$label · $REPLY left"
                else duration $elapsed; note "$label · $REPLY so far"
                fi
                (( next_note += every ))
              fi
              zselect -t 100
            fi
          done
          # An `if`, not `&&`: a false test would become the function's exit status,
          # and a finished countdown outside a terminal would look like a failure.
          if (( is_tty )); then printf '\r\e[2K\e[?25h'; fi
        }

        header "Keep Awake"

        # -w: caffeinate quits by itself when this script does, even after kill -9,
        # so a stopped run can never leave the Mac awake forever.
        caffeinate -dims -w $$ &
        caffeinate_pid=$!

        trap 'kill $caffeinate_pid 2>/dev/null; (( is_tty )) && printf "\r\e[2K\e[?25h"; note "Normal sleep is back."; print' EXIT
        trap 'exit 0' INT TERM

        if (( $# )); then
          parse_minutes $1; total=$REPLY
          strftime -s until '%H:%M' $(( EPOCHSECONDS + total ))
          duration $total
          ok "Awake for $BOLD$REPLY$RESET, until $BOLD$until$RESET"
        else
          total=0
          ok "Awake until you stop it"
        fi
        print
        countdown $total "Awake" "$GRAD_COOL" 900
        """#),

        ToolboxScript(.system, "toggle-hidden-files.sh", #"""
        #!/bin/zsh
        # @name: Toggle Hidden Files
        # @description: Shows or hides dotfiles in Finder, and keeps it that way

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Toggle Hidden Files"
        current=$(defaults read com.apple.finder AppleShowAllFiles 2>/dev/null || print 0)
        if [[ "$current" == (1|true|TRUE|YES) ]]; then show=false; else show=true; fi
        defaults write com.apple.finder AppleShowAllFiles -bool $show || fail "Couldn't change Finder's setting."
        killall Finder 2>/dev/null
        if $show; then ok "Hidden files are now shown in Finder."; else ok "Hidden files are now hidden in Finder."; fi
        print
        footer "Run it again to switch back · ⌘⇧. does the same in a single Finder window"
        """#),

        ToolboxScript(.system, "copy-ssh-key.sh", #"""
        #!/bin/zsh
        # @name: Copy SSH Public Key
        # @description: Copies your SSH public key, ready to paste into GitHub or a server
        # @args: [key name]  e.g. id_ed25519

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Copy SSH Public Key"
        if (( $# > 0 )); then
          candidates=(~/.ssh/${1%.pub}.pub)
        else
          candidates=(~/.ssh/id_ed25519.pub ~/.ssh/id_ecdsa.pub ~/.ssh/id_rsa.pub ~/.ssh/*.pub(N))
        fi

        for key in $candidates; do
          [[ -f "$key" ]] || continue
          pbcopy < "$key"
          parts=(${=$(<"$key")})
          kv Key "~/.ssh/${key:t}"
          kv Type "${parts[1]}"
          kv Comment "${parts[3,-1]:-none}"
          kv Fingerprint "$(ssh-keygen -lf "$key" 2>/dev/null | awk '{ print $2 }')"
          print
          block "$(<"$key")"
          print
          footer "Copied · paste it into GitHub > Settings > SSH keys, or a server's authorized_keys"
          exit 0
        done

        fail "No public key found${1:+ named ${1%.pub}} in ~/.ssh." 'Create one in Terminal: ssh-keygen -t ed25519 -C "you@example.com"'
        """#),
    ]
}
