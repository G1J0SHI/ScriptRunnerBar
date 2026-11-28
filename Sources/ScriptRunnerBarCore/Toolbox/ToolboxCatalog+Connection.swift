extension ToolboxCatalog {
    /// How this Mac is connected: interfaces, VPN and internet speed.
    static let connection: [ToolboxScript] = [
        ToolboxScript(.network, "network-info.sh", #"""
        #!/bin/zsh
        # @name: Network Info
        # @description: Your connection at a glance: active interfaces in priority order with their IPs and gateway ping, DNS servers, proxy, VPN and public IP. No arguments.

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiNetwork)
        \#(ToolboxSnippets.macFacts)

        nwi=$(scutil --nwi 2>/dev/null)

        address_of() {
          REPLY=$(awk -v dev="$1" '$1 == dev && /flags/ {found = 1; next} found && /address/ {print $3; exit}' <<< "$nwi")
        }

        gateway_of() {
          REPLY=$(netstat -rn -f inet 2>/dev/null | awk -v dev="$1" '$1 == "default" && $NF == dev && $2 !~ /^link/ {print $2; exit}')
        }

        # Average ping to $1 in ms, empty when nothing answers.
        ping_ms() {
          REPLY=$(ping -c 3 -i 0.2 -t 2 "$1" 2>/dev/null | awk -F'/' '/round-trip/ {printf "%.0f", $5}')
        }

        gateway_line() {
          local gateway=$1 ms
          ping_ms $gateway; ms=$REPLY
          if [[ -z $ms ]]; then
            REPLY="$gateway  ${DIM}does not answer ping$RESET"
            return
          fi
          grade down $ms 100 30 5; badge $REPLY "$ms ms"
          REPLY="$gateway  $REPLY"
        }

        show_interface() {
          local iface=$1 role=$2
          port_name $iface; local kind=$REPLY
          print
          print -r -- "   $BOLD$iface$RESET  $DIM$kind · $role$RESET"
          address_of $iface; kv IP "${REPLY:-—}"
          if [[ $kind == Wi-Fi ]]; then
            wifi_name $iface; [[ -n $REPLY ]] && kv Network "$REPLY"
          fi
          gateway_of $iface
          if [[ -n $REPLY ]]; then gateway_line $REPLY; kv Gateway "$REPLY"; fi
        }

        dns_servers() {
          local -a servers=(${(f)"$(scutil --dns 2>/dev/null |
            awk '/^resolver #1/ {on = 1; next} on && /^resolver/ {exit} on && /nameserver/ {print $3}')"})
          REPLY=${(j:, :)servers}
        }

        proxy_setting() {
          local -A p=("${(@f)$(scutil --proxy 2>/dev/null | awk -F' : ' '
            {gsub(/^ +/, "", $1)}
            $1 ~ /^(HTTPSEnable|HTTPSProxy|HTTPSPort|ProxyAutoConfigEnable|ProxyAutoConfigURLString)$/ {print $1; print $2}')}")
          if [[ ${p[HTTPSEnable]} == 1 ]]; then REPLY="${p[HTTPSProxy]}:${p[HTTPSPort]}"
          elif [[ ${p[ProxyAutoConfigEnable]} == 1 ]]; then REPLY="auto config  $DIM${p[ProxyAutoConfigURLString]#*://}$RESET"
          else REPLY=none
          fi
          local env_proxy=${HTTPS_PROXY:-${https_proxy-}}
          [[ -n $env_proxy ]] && REPLY+="  ${DIM}shell: $env_proxy$RESET"
        }

        # A top-level string field of a flat JSON object, enough for ipinfo.io and
        # no jq needed (older macOS has none).
        json_field() {
          [[ $1 =~ "\"$2\" *: *\"([^\"]*)\"" ]] && REPLY=$match[1] || REPLY=''
        }

        public_ip() {
          local json=$(curl -s --max-time 4 https://ipinfo.io/json 2>/dev/null)
          json_field "$json" ip; local ip=$REPLY
          if [[ -z $ip ]]; then
            REPLY="${DIM}unavailable: ipinfo.io blocked or behind a proxy$RESET"
            return
          fi
          local -a place=()
          json_field "$json" city;    [[ -n $REPLY ]] && place+=("$REPLY")
          json_field "$json" country; [[ -n $REPLY ]] && place+=("$REPLY")
          json_field "$json" org;     local org=$REPLY
          REPLY="$ip  $DIM${(j:, :)place}${org:+ · $org}$RESET"
        }

        header "Network Info"

        active_interfaces
        ifaces=($reply)
        (( $#ifaces )) || fail "Offline: no active network interface." "Check Wi-Fi, the cable or the hotspot."

        physical=(${ifaces:#${~TUNNEL}})
        tunnels=(${(M)ifaces:#${~TUNNEL}})

        if (( $#physical )); then
          badge 2 Online; state=$REPLY
        else
          badge 1 "Tunnel only"; state=$REPLY
        fi
        port_name ${physical[1]:-${ifaces[1]}}
        print -r -- "   $state  ${DIM}over $REPLY${tunnels:+, through a VPN}$RESET"

        for iface in $ifaces; do
          if (( ${ifaces[(i)$iface]} == 1 )); then role='default route'
          elif (( $#tunnels )) && ! is_tunnel $iface; then role='carries the VPN'
          else role='backup'
          fi
          show_interface $iface "$role"
        done

        section "Internet"
        dns_servers; kv DNS "${REPLY:-—}"
        proxy_setting; kv Proxy "$REPLY"
        public_ip; kv "Public IP" "$REPLY"
        print

        footer "$(hostname -s) · $(scutil --get ComputerName 2>/dev/null)"
        """#),

        ToolboxScript(.network, "speed-test.sh", #"""
        #!/bin/zsh
        # @name: Internet Speed
        # @description: Measure download, upload, latency and responsiveness with Apple's built-in networkQuality. Live gauges in a terminal, a colour report everywhere. Takes 30-60 seconds. No arguments. NO_COLOR=1 for plain text.

        # networkQuality prints live numbers only to a terminal, so it runs under
        # script(1), which gives it a pseudo-terminal, and its log is polled. A plain
        # pipe would leave the spinner frozen through the slow connect phase.

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)
        \#(ToolboxSnippets.uiNetwork)
        # Each tool keeps what it saves in ~/Library/Application Support/ScriptRunnerBar/<tool>,
        # readable only by you. Hands the folder back in REPLY.
        data_dir() {
          REPLY="$HOME/Library/Application Support/ScriptRunnerBar/$1"
          mkdir -p -m 700 "$REPLY" || fail "Could not create $REPLY"
        }

        readonly NQ=/usr/bin/networkQuality
        readonly BAR_WIDTH=30
        # The gauge is logarithmic: 0.1 Mbps is empty, 2 Gbps is full.
        readonly SCALE_MIN=0.1 SCALE_MAX=2000
        readonly GRAD_DOWN=$GRAD_COOL GRAD_UP=$GRAD_WARM

        readonly SPEED='([0-9.]+) ([KMG]?bps)'
        readonly LIVE_PATTERN="^Downlink: $SPEED, [0-9]+ RPM - Uplink: $SPEED"

        # --- Numbers -----------------------------------------------------------------

        to_mbps() {
          case $2 in
            bps)  REPLY=$(( $1 / 1e6 )) ;;
            Kbps) REPLY=$(( $1 / 1e3 )) ;;
            Mbps) REPLY=$(( $1 * 1.0 )) ;;
            Gbps) REPLY=$(( $1 * 1e3 )) ;;
            *)    REPLY=0.0 ;;
          esac
        }

        to_ms() {
          case $2 in
            seconds)      REPLY=$(( $1 * 1e3 )) ;;
            milliseconds) REPLY=$(( $1 * 1.0 )) ;;
            *)            REPLY='' ;;
          esac
        }

        fmt_speed() {
          local m=$1
          if   (( m >= 1000 )); then printf -v REPLY '%.2f Gbps' $(( m / 1000 ))
          elif (( m >= 100 ));  then printf -v REPLY '%.0f Mbps' $m
          elif (( m >= 1 ));    then printf -v REPLY '%.1f Mbps' $m
          elif (( m > 0 ));     then printf -v REPLY '%.0f Kbps' $(( m * 1000 ))
          else REPLY='—'
          fi
        }

        scale_frac() {
          if (( $1 <= SCALE_MIN )); then REPLY=0.0; return; fi
          REPLY=$(( (log10($1) - log10(SCALE_MIN)) / (log10(SCALE_MAX) - log10(SCALE_MIN)) ))
        }

        # arrow, label, Mbps, gradient, colour of the number (optional).
        speed_row() {
          fmt_speed $3; local text=$REPLY
          scale_frac $3; bar $REPLY $BAR_WIDTH "$4"; local gauge=$REPLY
          grad_at 1 2 "$4"
          row "$REPLY" "$1" "$2" "${5-}" "$text" "$gauge"
        }

        scale_row() {
          local line=${(l:BAR_WIDTH + 2:: :)${:-}} label mbps
          for mbps label in 1 1 10 10 100 100 1000 1G; do
            scale_frac $mbps
            local at=$(( int(REPLY * BAR_WIDTH) ))
            line[at+1,at+${#label}]=$label
          done
          printf '%s%s%s%s\n' "${(l:GAUGE_COLUMN:: :)${:-}}" "$DIM" "$line" "$RESET"
        }

        # --- Running the test ----------------------------------------------------------

        live_dl=0.0 live_ul=0.0 live_lines=0 nq_pid='' log=''

        cleanup() {
          if [[ -n $nq_pid ]]; then pkill -P $nq_pid 2>/dev/null; kill $nq_pid 2>/dev/null; fi
          [[ -n $log ]] && rm -f "$log"
          (( is_tty )) && printf '\e[?25h'
        }

        read_live() {
          local text=$(<$log)
          [[ $text == *'Downlink: '* ]] || return
          [[ "Downlink: ${text##*Downlink: }" =~ $LIVE_PATTERN ]] || return
          to_mbps $match[1] $match[2]; live_dl=$REPLY
          to_mbps $match[3] $match[4]; live_ul=$REPLY
        }

        phase_label() {
          if   (( live_ul > 0 )); then REPLY="Measuring upload"
          elif (( live_dl > 0 )); then REPLY="Measuring download"
          else REPLY="Connecting to Apple's test server"
          fi
        }

        draw_live() {
          local -a frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
          (( live_lines )) && printf '\e[%dA' $live_lines
          local label=$2; clock $SECONDS; local elapsed=$REPLY
          grad_at $(( $1 % 10 + 1 )) 10 "$GRAD_TITLE"
          printf '\e[2K   %s%s%s  %s  %s%s%s\n\e[2K\n' "$REPLY" "${frames[$1 % 10 + 1]}" "$RESET" "$label" "$DIM" "$elapsed" "$RESET"
          printf '\e[2K'; speed_row ↓ Download $live_dl "$GRAD_DOWN"
          printf '\e[2K'; speed_row ↑ Upload $live_ul "$GRAD_UP"
          live_lines=4
        }

        run_test() {
          log=$(mktemp -t speed-test) || fail "Could not create a temp file."
          (( is_tty )) && printf '\e[?25l'

          script -q /dev/null $NQ -s < /dev/null > $log 2>&1 &
          nq_pid=$!

          local frame=0 announced=''
          while kill -0 $nq_pid 2>/dev/null; do
            read_live
            phase_label
            if (( is_tty )); then
              draw_live $frame "$REPLY"
            elif [[ $REPLY != $announced ]]; then
              note "⋯  $REPLY"; announced=$REPLY
            fi
            (( frame++ ))
            zselect -t 10
          done
          wait $nq_pid 2>/dev/null
          nq_pid=''
          (( live_lines )) && printf '\e[%dA\e[J' $live_lines
        }

        # --- Reading the summary -------------------------------------------------------

        dl='' ul='' idle_ms='' load_ms='' load_rpm='' load_word=''

        parse_summary() {
          local text=$(<$log) direction
          [[ $text =~ "Downlink capacity: $SPEED" ]] && { to_mbps $match[1] $match[2]; dl=$REPLY }
          [[ $text =~ "Uplink capacity: $SPEED" ]] && { to_mbps $match[1] $match[2]; ul=$REPLY }
          [[ $text =~ 'Idle Latency: ([0-9.]+) ([a-z]+)' ]] && { to_ms $match[1] $match[2]; idle_ms=$REPLY }

          # Under load, report the worse direction.
          for direction in Downlink Uplink; do
            [[ $text =~ "$direction Responsiveness: ([A-Za-z]+) \\(([0-9.]+) ([a-z]+) \\| ([0-9]+) RPM\\)" ]] || continue
            if [[ -z $load_rpm ]] || (( match[4] < load_rpm )); then
              load_word=$match[1] load_rpm=$match[4]
              to_ms $match[2] $match[3]; load_ms=$REPLY
            fi
          done

          [[ -n $dl || -n $ul ]] && return
          local reason="The test did not finish."
          if [[ $text =~ 'NSLocalizedDescription=([^,]+)' ]]; then reason=$match[1]
          elif [[ $text =~ $'Error: ([^\r\n]+)' ]]; then reason=$match[1]
          fi
          fail "$reason" \
            "Apple's test servers (mensura.cdn-apple.com) may be slow or blocked on VPN or a proxy." \
            "Try again, or off VPN."
        }

        # --- Report ----------------------------------------------------------------------

        print_verdict() {
          # Minimum download Mbps : words. The last one reached wins, and its
          # position lights that many bars of the signal meter.
          local -a verdicts=("0:Crawling" "5:Slow" "25:Decent" "100:Fast" "500:Blazing fast")
          local -a glyphs=(▁ ▃ ▅ ▇ █)
          local level=0 i meter=''
          for (( i = 1; i <= $#verdicts; i++ )); do
            (( ${dl:-0} >= ${verdicts[i]%%:*} )) && level=$i
          done
          for (( i = 1; i <= $#glyphs; i++ )); do
            if (( i <= level )); then grad_at $i $#glyphs "$GRAD_TITLE"; else REPLY=$TRACK; fi
            meter+="$REPLY${glyphs[i]}"
          done
          fmt_speed ${dl:-0}; local down=$REPLY
          fmt_speed ${ul:-0}; local up=$REPLY
          gradient_text "${verdicts[level]#*:}"
          print -r -- "   $meter$RESET  $REPLY  $DIM·  $down down · $up up$RESET"
          print
        }

        print_speeds() {
          grade up ${dl:-0} 5 25 100; speed_row ↓ Download ${dl:-0} "$GRAD_DOWN" "$LEVEL_COLORS[REPLY + 1]"
          grade up ${ul:-0} 2 10 50;  speed_row ↑ Upload ${ul:-0} "$GRAD_UP" "$LEVEL_COLORS[REPLY + 1]"
          scale_row
          print
        }

        print_latency() {
          local accent level value; grad_at 1 2 "$GRAD_TITLE"; accent=$REPLY
          if [[ -n $idle_ms ]]; then
            grade down $idle_ms 150 80 30; level=$REPLY; badge $level
            printf -v value '%.0f ms' $idle_ms
            row "$accent" ◷ Latency "$LEVEL_COLORS[level + 1]" "$value" "$REPLY"
          fi
          if [[ -n $load_ms ]]; then
            local -A levels=(Low 0 Medium 1 High 2)
            level=${levels[$load_word]:-0}; badge $level $load_word
            printf -v value '%.0f ms' $load_ms
            row "$accent" ⇅ Loaded "$LEVEL_COLORS[level + 1]" "$value" \
              "$REPLY  $DIM· $load_rpm RPM while busy$RESET"
          fi
          print
        }

        print_activities() {
          # Label : min download Mbps : min upload Mbps : max idle latency ms
          local -a activities=(
            "Browsing:1:0.5:1000" "HD video:5:0:1000" "4K video:25:0:1000"
            "Video calls:3:3:150" "Gaming:3:1:60"     "Big uploads:0:20:1000"
          )
          local entry line='' count=0
          for entry in $activities; do
            local -a need=("${(@s.:.)entry}")
            if (( ${dl:-0} >= need[2] && ${ul:-0} >= need[3] && ${idle_ms:-0} <= need[4] )); then
              line+="$GREEN● ${(r:14:)need[1]}$RESET"
            else
              line+="$TRACK○ $DIM${(r:14:)need[1]}$RESET"
            fi
            if (( ++count % 3 == 0 )); then print -r -- "   $line"; line=''; fi
          done
          print
        }

        # --- History -----------------------------------------------------------------------

        readonly KEEP_RUNS=100

        # Field $2 of a saved run: 1 time, 2 down, 3 up, 4 idle ms, 5 connection.
        run_field() { REPLY=${${(ps:\t:)1}[$2]} }

        # Saves this run locally and compares it with the ones before.
        print_history() {
          data_dir speed-test; local file="$REPLY/history.tsv" down up
          printf -v down '%.3f' ${dl:-0}
          printf -v up '%.3f' ${ul:-0}
          print -r -- "$EPOCHSECONDS"$'\t'"$down"$'\t'"$up"$'\t'"${idle_ms:-}"$'\t'"$via" >> $file
          local -a runs=("${(@f)$(tail -$KEEP_RUNS $file)}")
          print -rl -- $runs > $file

          section "History"
          if (( $#runs < 2 )); then
            note "First saved test. Run it again later, or on another network, to compare."
            print
            return
          fi

          local -a downs=()
          local entry total=0
          # Not runs[-10,-1]: zsh returns nothing when there are fewer than ten.
          local first=$(( $#runs > 10 ? $#runs - 9 : 1 ))
          for entry in ${runs[first,-1]}; do run_field "$entry" 2; downs+=($REPLY); done
          for entry in ${runs[1,-2]}; do run_field "$entry" 2; (( total += REPLY )); done
          local average=$(( total / ($#runs - 1) ))

          sparkline $downs; local spark=$REPLY
          grad_at 1 2 "$GRAD_TITLE"
          row "$REPLY" ≈ Trend "" "" "$spark  ${DIM}last $#downs downloads$RESET"

          fmt_speed $average; local average_text=$REPLY
          local change=$(( average > 0 ? (${dl:-0} - average) * 100.0 / average : 0 ))
          local verdict
          if   (( change >= 10 ));  then verdict="$GREEN$(( int(change) ))% faster$RESET than"
          elif (( change <= -10 )); then verdict="$AMBER$(( int(-change) ))% slower$RESET than"
          else verdict="about the same as"
          fi
          print -r -- "${(l:GAUGE_COLUMN:: :)${:-}}This test is $verdict your average of $average_text"

          run_field "$runs[-2]" 1; ago $(( EPOCHSECONDS - REPLY )); local when=$REPLY
          run_field "$runs[-2]" 2; fmt_speed $REPLY; local before=$REPLY
          run_field "$runs[-2]" 5
          detail_line "Before this: $before, $when, via $REPLY"
          print
        }

        # --- Main ------------------------------------------------------------------------

        # Top level on purpose: in zsh an EXIT trap set inside a function fires
        # when that function returns, which would delete the log too early.
        trap cleanup EXIT
        trap 'exit 130' INT TERM

        [[ -x $NQ ]] || fail "networkQuality not found." "It ships with macOS 12 and later."
        header "Internet Speed"
        run_test
        parse_summary
        print_verdict
        print_speeds
        print_latency
        print_activities
        connection_summary; via=$REPLY
        print_history
        footer "via $via · took ${SECONDS}s · Apple networkQuality"
        """#),
    ]
}
