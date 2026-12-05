// swiftlint:disable file_length
// One file per category on purpose: it is script text, not logic, and keeping a category together is the point.

extension ToolboxCatalog {
    static let system: [ToolboxSource] = [
        // MARK: - Status

        ToolboxSource("mac-health.sh", #"""
        #!/bin/zsh
        # @name: Mac Health
        # @description: One screen of CPU, memory, disk, battery and uptime, plus the busiest apps. Exits 0 when healthy, 1 on a warning and 2 on trouble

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

        ToolboxSource("top-processes.sh", #"""
        #!/bin/zsh
        # @name: What's Using My Mac
        # @description: The apps using the most CPU and memory right now, with helper processes counted under their app, plus memory pressure, swap, load and heat. For when the fans spin up

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        header "What's Using My Mac"
        # Helpers live inside their app's bundle, so the first .app in the path names the app they belong to.
        usage_by_app=(${(f)"$(ps -Axo pcpu=,rss=,comm= | awk '{
          cpu = $1; rss = $2; $1 = ""; $2 = ""; command = substr($0, 3)
          name = command; at = index(command, ".app/")
          if (at) name = substr(command, 1, at - 1)
          sub(/.*\//, "", name)
          total_cpu[name] += cpu; total_rss[name] += rss; count[name]++
        } END { for (name in count) printf "%.1f\t%d\t%d\t%s\n", total_cpu[name], total_rss[name], count[name], name }')"})
        (( $#usage_by_app )) || fail "Couldn't read the process list."
        cores=$(sysctl -n hw.ncpu)

        show() {
          local entry fields detail
          for entry in "$@"; do
            fields=("${(@ps:\t:)entry}")
            clip "$fields[4]" 26; pad "$REPLY" 26; local name=$REPLY
            (( fields[3] > 1 )) && detail="${DIM}$fields[3] processes$RESET" || detail=""
            if [[ $mode == cpu ]]; then
              bar $(( fields[1] / (cores * 100.0) )) 16 "$GRAD_WARM"
              printf '   %s %6.1f %%  %s  %s\n' "$name" $fields[1] "$REPLY" "$detail"
            else
              human_bytes $(( fields[2] * 1024 )); pad "$REPLY" 8
              print -r -- "   $name $REPLY  $detail"
            fi
          done
        }

        section "CPU ${DIM}(100 % is one core of $cores)$RESET"
        mode=cpu; show ${${(On)usage_by_app}[1,8]}
        section "Memory"
        mode=memory; show ${(f)"$(print -l -- $usage_by_app | sort -t$'\t' -k2,2nr | head -8)"}

        section "System"
        load=(${=${${(s: :)$(sysctl -n vm.loadavg)}[2,4]}})
        kv Load "${(j: · :)load} ${DIM}(1, 5 and 15 minutes; $cores cores)$RESET"
        free=$(memory_pressure -Q 2>/dev/null | sed -nE 's/.*percentage: ([0-9]+)%.*/\1/p')
        [[ -n $free ]] && kv Memory "$free % free"
        swap=$(sysctl -n vm.swapusage | sed -nE 's/.*used = ([0-9.]+)M.*/\1/p')
        [[ -n $swap ]] && { human_bytes $(( swap * 1000000 )); kv Swap "$REPLY used"; }
        limit=$(pmset -g therm 2>/dev/null | sed -nE 's/.*CPU_Speed_Limit[^0-9]*([0-9]+).*/\1/p')

        print
        problems=0
        (( load[1] > cores )) && { warn "More work is waiting than there are cores, so things will feel slow"; problems=1; }
        [[ -n $free ]] && (( free < 20 )) && { warn "Memory is tight: macOS is compressing and swapping. Quitting the biggest app helps most"; problems=1; }
        [[ -n $limit ]] && (( limit < 100 )) && { warn "The Mac is hot and running at $limit % speed"; problems=1; }
        (( problems )) || ok "Nothing is struggling"
        footer "To stop one, quit it normally; Find Process shows its PIDs if it won't quit"
        """#),

        ToolboxSource("find-process.sh", #"""
        #!/bin/zsh
        # @name: Find Process
        # @description: Processes whose name or command line contains some text, with CPU, memory, how long they have run and any port they listen on. Exits 1 when none match
        # @arg name: text -- Part of a process name or command line, such as node or postgres

        \#(ToolboxSnippets.ui)

        pattern=${1:-}
        [[ -n $pattern ]] || usage "Give me some text to look for." "For example: node, postgres, or a port's program"
        header "Find Process"
        note "Matching \"$pattern\", busiest first"

        self=${0:t}
        pids=() lines=()
        while read -r pid parent cpu mem elapsed command; do
          [[ $pid == $$ || $parent == $$ || $command == *$self* || $command == "ps -axro"* ]] && continue
          [[ ${command:l} == *${pattern:l}* ]] || continue
          pids+=($pid)
          clip "$command" 58
          lines+=("$pid|$cpu|$mem|$elapsed|$REPLY")
        done < <(ps -axro pid=,ppid=,pcpu=,pmem=,etime=,command= 2>/dev/null)

        if (( $#pids == 0 )); then
          print
          warn "Nothing running matches \"$pattern\""
          footer "The match is on the whole command line, ignoring case"
          exit 1
        fi

        typeset -A listening
        for entry in ${(f)"$(lsof -nP -iTCP -sTCP:LISTEN -a -p ${(j:,:)pids} -Fpn 2>/dev/null)"}; do
          case $entry in
            p*) current=${entry#p} ;;
            n*) listening[$current]+="${listening[$current]:+, }${entry##*:}" ;;
          esac
        done

        shown=0
        section "Running"
        for line in $lines; do
          (( shown >= 25 )) && break
          shown=$(( shown + 1 ))
          fields=("${(@s:|:)line}")
          print -r -- "   $BOLD$fields[1]$RESET  ${DIM}$fields[2]% cpu · $fields[3]% mem · up $fields[4]$RESET"
          print -r -- "      $fields[5]"
          [[ -n ${listening[$fields[1]]} ]] && print -r -- "      ${CYAN}listening on ${listening[$fields[1]]}$RESET"
        done
        (( $#lines > 25 )) && note "…and $(( $#lines - 25 )) more"

        print
        (( $#pids == 1 )) && noun=process || noun=processes
        ok "$#pids $noun match"
        footer "To stop one: kill PID in a terminal. To free a port, use Kill Port"
        """#),

        ToolboxSource("launch-agents.sh", #"""
        #!/bin/zsh
        # @name: Launch Agents
        # @description: Everything set to start by itself (LaunchAgents and LaunchDaemons): whether it is running and whether its program still exists

        \#(ToolboxSnippets.ui)

        header "Launch Agents"
        note "Leftovers from apps you removed show up as a missing program"

        # launchctl list: PID, last exit status, label. Only this user's jobs are visible without sudo.
        typeset -A jobs
        while read -r pid last label; do jobs[$label]="$pid $last"; done < <(launchctl list 2>/dev/null | tail -n +2)

        plist_value() { plutil -extract "$2" raw -o - "$1" 2>/dev/null }

        total=0 missing=0
        for folder in ~/Library/LaunchAgents /Library/LaunchAgents /Library/LaunchDaemons; do
          section "${folder/#$HOME/~}"
          files=($folder/*.plist(N))
          if (( $#files == 0 )); then item "none"; continue; fi
          for file in $files; do
            total=$(( total + 1 ))
            label=$(plist_value $file Label); label=${label:-${file:t:r}}
            program=$(plist_value $file Program); program=${program:-$(plist_value $file ProgramArguments.0)}
            state="not loaded"
            [[ $folder == /Library/LaunchDaemons ]] && state="runs as root"
            if [[ -n ${jobs[$label]} ]]; then
              job=(${=jobs[$label]})
              if [[ $job[1] != - ]]; then state="running, pid $job[1]"
              elif [[ $job[2] != 0 ]]; then state="loaded, last exit $job[2]"
              else state="loaded, idle"
              fi
            fi
            clip "$label" 44; pad "$REPLY" 44
            if [[ -n $program && ! -e $program ]]; then
              bad "$REPLY ${DIM}program not found: ${program/#$HOME/~}${RESET}"; missing=$(( missing + 1 ))
            elif [[ $state == loaded,\ last\ exit* ]]; then
              warn "$REPLY ${DIM}$state${RESET}"
            else
              ok "$REPLY ${DIM}$state${RESET}"
            fi
          done
        done

        print
        (( total == 1 )) && noun=item || noun=items
        if (( missing )); then warn "$total $noun, $missing with a missing program (probably left behind)"
        else ok "$total $noun, all programs present"
        fi
        footer "To switch one off: launchctl bootout gui/\$UID/LABEL, then delete its .plist yourself"
        """#),

        ToolboxSource("app-inventory.sh", #"""
        #!/bin/zsh
        # @name: App Inventory
        # @description: Every app with its version, whether it runs natively on Apple silicon or needs Rosetta, which came from the App Store, and the ones not opened in six months
        # @arg folder?: folder -- A folder of apps to check (default: /Applications and ~/Applications)

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        header "App Inventory"
        if [[ -n ${1:-} ]]; then
          folders=(${1/#\~/$HOME})
          [[ -d $folders[1] ]] || fail "Not a folder: $1"
        else
          folders=(/Applications ~/Applications)
        fi
        apps=()
        for folder in $folders; do apps+=($folder/*.app(N) $folder/*/*.app(N)); done
        (( $#apps )) || fail "No apps in ${(j:, :)folders}"

        # One mdls call for every app: their last-opened dates, separated by NULs.
        last_used=("${(@0)$(mdls -raw -name kMDItemLastUsedDate $apps 2>/dev/null)}")
        apple_silicon=0; [[ $(uname -m) == arm64 ]] && apple_silicon=1
        stale_after=$(( EPOCHSECONDS - 182 * 86400 ))
        typeset -a intel stale
        native=0 universal=0 store=0 index=0
        for app in $apps; do
          index=$(( index + 1 ))
          plist="$app/Contents/Info.plist"
          [[ -f $plist ]] || continue
          executable=$(plutil -extract CFBundleExecutable raw -o - "$plist" 2>/dev/null)
          version=$(plutil -extract CFBundleShortVersionString raw -o - "$plist" 2>/dev/null)
          archs=" $(lipo -archs "$app/Contents/MacOS/$executable" 2>/dev/null) "
          [[ -d $app/Contents/_MASReceipt ]] && store=$(( store + 1 ))
          label="${app:t:r} ${DIM}${version}$RESET"
          if [[ $archs == *" arm64"* && $archs == *x86_64* ]]; then universal=$(( universal + 1 ))
          elif [[ $archs == *" arm64"* ]]; then native=$(( native + 1 ))
          elif [[ $archs == *x86_64* ]]; then intel+=("$label")
          fi
          used=${last_used[index]}
          if [[ -z $used || $used == "(null)" ]]; then
            stale+=("0 $label ${DIM}never opened$RESET")
          else
            strftime -r -s when '%Y-%m-%d %H:%M:%S' "${used% *}" 2>/dev/null || when=$EPOCHSECONDS
            (( when < stale_after )) && { ago $(( EPOCHSECONDS - when )); stale+=("$when $label ${DIM}opened $REPLY$RESET"); }
          fi
        done

        if (( apple_silicon )); then
          section "Intel only, running under Rosetta"
          if (( $#intel )); then for app in $intel; do warn "$app"; done; else ok "None: every app runs natively"; fi
        fi
        section "Not opened in six months"
        if (( $#stale )); then
          for entry in ${${(on)stale}[1,25]}; do item "${entry#* }"; done
          (( $#stale > 25 )) && note "   and $(( $#stale - 25 )) more"
          [[ ${(M)stale:#0 *} ]] && note "   Apps that only run in the background, like security tools, never count as opened"
        else
          ok "You use everything you have"
        fi

        section "Summary"
        kv Apps "$#apps ${DIM}($store from the App Store)$RESET"
        (( apple_silicon )) && kv Native "$native Apple silicon only, $universal universal, $#intel Intel only"
        print
        footer "Apple is phasing Rosetta out, so look for updates of the Intel-only apps"
        """#),

        // MARK: - Disk space

        ToolboxSource("storage.sh", #"""
        #!/bin/zsh
        # @name: Storage
        # @description: Where your space went: each drive's free space, your home folder by size, the Trash and Time Machine snapshots. The first run may ask for access to your folders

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

        ToolboxSource("big-files.sh", #"""
        #!/bin/zsh
        # @name: Big Files
        # @description: The largest files in your home folder or another, found in a second with Spotlight; it never deletes anything
        # @arg minimum?: number = 500 -- The smallest size to list, in MB
        # @arg folder?: folder -- Where to look (default: your home folder)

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

        ToolboxSource("dev-caches.sh", #"""
        #!/bin/zsh
        # @name: Developer Caches
        # @description: How much space Xcode device support, simulator, SwiftPM, CocoaPods, npm, Yarn, Gradle, pip and Homebrew caches take; read-only

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "Developer Caches"
        # Xcode Archives are left out on purpose: they hold the dSYMs that
        # symbolicate crash reports. This only measures.
        caches=(
          "Xcode device support|$HOME/Library/Developer/Xcode/iOS DeviceSupport"
          "Simulator caches|$HOME/Library/Developer/CoreSimulator/Caches"
          "SwiftPM|$HOME/Library/Caches/org.swift.swiftpm"
          "CocoaPods|$HOME/Library/Caches/CocoaPods"
          "Carthage|$HOME/Library/Caches/org.carthage.CarthageKit"
          "npm|$HOME/.npm/_cacache"
          "Yarn|$HOME/Library/Caches/Yarn"
          "Gradle|$HOME/.gradle/caches"
          "pip|$HOME/Library/Caches/pip"
          "Homebrew downloads|$HOME/Library/Caches/Homebrew"
        )
        # "bytes|label|folder" for each cache that exists, biggest first.
        found=()
        total=0
        for entry in $caches; do
          folder="${entry#*|}"
          [[ -d "$folder" ]] || continue
          bytes=$(( $(du -sk "$folder" 2>/dev/null | cut -f1) * 1024 ))
          (( total += bytes ))
          found+=("$bytes|$entry")
        done
        found=(${(On)found})
        (( ${#found} )) || { ok "No developer caches on this Mac."; print; footer "Nothing to measure"; exit 0; }

        largest=${found[1]%%|*}
        (( largest > 0 )) || largest=1
        for entry in $found; do
          bytes=${entry%%|*} rest=${entry#*|}
          label=${rest%%|*} folder=${rest#*|}
          human_bytes $bytes; size=$REPLY
          bar $(( bytes * 1.0 / largest )) 14 "$GRAD_WARM"
          printf '   %s%9s%s  %s  %s\n' "$BOLD" "$size" "$RESET" "$REPLY" "$label"
        done

        human_bytes $total
        print
        footer "$REPLY in all · read-only: each tool can clear its own cache when you want the space back"
        """#),

        ToolboxSource("find-node-modules.sh", #"""
        #!/bin/zsh
        # @name: Find node_modules
        # @description: Lists node_modules folders by size, so you can see which projects take the space; read-only
        # @arg folder?: folder -- Where to look (default: your home folder)

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "Find node_modules"
        folder="$HOME"
        (( $# )) && folder="$1"
        [[ -d "$folder" ]] || usage "Not a folder: $folder" "Pass the folder to search, e.g. ~/Code"

        note "Searching ${folder/#$HOME/~}…"
        print
        dirs=(${(f)"$(find "$folder" \( -path "$HOME/Library" -o -path "$HOME/.Trash" \) -prune -o -type d -name node_modules -prune -print 2>/dev/null)"})
        if (( ${#dirs} == 0 )); then
          ok "No node_modules folders found."
          print
          footer "Nothing to list"
          exit 0
        fi

        # "kilobytes<TAB>path", biggest first.
        sizes=(${(f)"$(du -sk $dirs 2>/dev/null | sort -rn)"})
        largest=${sizes[1]%%$'\t'*}
        (( largest > 0 )) || largest=1
        total=0
        for entry in $sizes; do
          kilobytes=${entry%%$'\t'*} dir=${entry#*$'\t'}
          (( total += kilobytes ))
          human_bytes $(( kilobytes * 1024 )); size=$REPLY
          bar $(( kilobytes * 1.0 / largest )) 14 "$GRAD_WARM"; gauge=$REPLY
          clip "${${dir:h}/#$HOME/~}" 44
          printf '   %s%9s%s  %s  %s\n' "$BOLD" "$size" "$RESET" "$gauge" "$REPLY"
        done

        human_bytes $(( total * 1024 )); total_text=$REPLY
        print
        plural ${#dirs} folder; count=$REPLY
        footer "$total_text in $count · read-only: remove a folder yourself, then reinstall with npm, yarn or pnpm"
        """#),

        // MARK: - Switches

        ToolboxSource("keep-awake.sh", #"""
        #!/bin/zsh
        # @name: Keep Awake
        # @description: Keeps the Mac and its display awake for a while, until a time of day, or until you stop it
        # @arg length?: text -- How long: 45m or 2h, or until a time like 17:30 (default: until you stop it)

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
        footer "Sleep is allowed again"
        """#),

        ToolboxSource("copy-ssh-key.sh", #"""
        #!/bin/zsh
        # @name: Copy SSH Public Key
        # @description: Copies your SSH public key, ready to paste into GitHub or a server
        # @arg key?: text -- The key's name, like id_ed25519 (default: ed25519, then ECDSA, then RSA)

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
