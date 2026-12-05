// swiftlint:disable file_length
// One file per category on purpose: it is script text, not logic, and keeping a category together is the point.

extension ToolboxCatalog {
    static let network: [ToolboxSource] = [
        // MARK: - This Mac's connection

        ToolboxSource("network-info.sh", #"""
        #!/bin/zsh
        # @name: Network Info
        # @description: Your connection at a glance: active interfaces in priority order with their IPs and gateway ping, DNS servers, proxy, VPN and public IP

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

        ToolboxSource("speed-test.sh", #"""
        #!/bin/zsh
        # @name: Internet Speed
        # @description: Download, upload, latency and responsiveness, measured in 30 to 60 seconds with Apple's built-in networkQuality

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

        ToolboxSource("dns-lookup.sh", #"""
        #!/bin/zsh
        # @name: DNS Lookup
        # @description: A, AAAA, CNAME, MX, NS and TXT records for a domain (or a URL's host)
        # @arg domain: text -- The name to look up, like example.com
        # @arg nameserver?: text -- Ask this DNS server instead, like 1.1.1.1

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "DNS Lookup"
        domain="${1:-}"
        server="${2:-}"
        [[ -n "$domain" ]] || usage "Which domain? Pass one, and optionally a nameserver to ask." "e.g. example.com 1.1.1.1"
        domain=${${domain#*://}%%/*}

        kv Domain "$domain"
        kv Asking "${server:-this Mac's resolver}"
        print
        records=0
        for type in A AAAA CNAME MX NS TXT; do
          answer=(${(f)"$(dig +short +time=3 +tries=1 ${server:+@$server} "$domain" "$type" 2>/dev/null | grep -v '^;')"})
          (( ${#answer} )) || continue
          label=$type
          for value in $answer; do
            printf '   %s%-6s%s %s\n' "$CYAN" "$label" "$RESET" "$value"
            label=""
            (( records++ ))
          done
        done
        (( records )) || fail "No records found for $domain." "Check the spelling, or your network."
        print
        footer "$records record(s)"
        """#),

        ToolboxSource("flush-dns.sh", #"""
        #!/bin/zsh
        # @name: Flush DNS Cache
        # @description: Clears macOS's DNS cache, for when a hostname resolves stale (asks for your password)

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Flush DNS Cache"
        note "macOS asks for your password to do this."
        print
        output=$(osascript -e 'do shell script "dscacheutil -flushcache; killall -HUP mDNSResponder" with administrator privileges' 2>&1) \
          || fail "The DNS cache wasn't flushed." "${output:-The password prompt was cancelled.}"
        ok "DNS cache flushed."
        print
        footer "The next lookup of every name goes to the network"
        """#),

        // MARK: - Servers

        ToolboxSource("listening-ports.sh", #"""
        #!/bin/zsh
        # @name: Listening Ports
        # @description: Every TCP port your processes are listening on, and who's behind it
        # @arg filter?: text -- Only ports or apps matching this, like node or 3000

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Listening Ports"
        filter="${1:-}"
        # One row per port and process: IPv4 and IPv6 listeners would otherwise show twice.
        rows=(${(f)"$(lsof +c 0 -nP -iTCP -sTCP:LISTEN 2>/dev/null \
          | awk 'NR > 1 { address = $9; port = address; sub(/.*:/, "", port); print port "\t" $1 "\t" $2 "\t" $3 "\t" address }' \
          | sort -t$'\t' -k1,1n -k3,3n | awk -F'\t' '!seen[$1 FS $3]++')"})
        if [[ -n "$filter" ]]; then rows=(${(M)rows:#*$filter*}); fi

        if (( ${#rows} == 0 )); then
          ok "Nothing is listening${filter:+ that matches \"$filter\"}."
          print
          footer "Only your own processes are shown"
          exit 0
        fi

        printf '\n      %s%-7s %-22s %-8s %-10s %s%s\n' "$DIM" PORT PROCESS PID USER ADDRESS "$RESET"
        for row in $rows; do
          IFS=$'\t' read -r port command pid user address <<< "$row"
          clip "${command//\\x20/ }" 22
          printf '   %s●%s  %s%-7s%s %-22s %s%-8s%s %-10s %s%s%s\n' "$CYAN" "$RESET" "$BOLD" "$port" "$RESET" \
            "$REPLY" "$DIM" "$pid" "$RESET" "$user" "$DIM" "$address" "$RESET"
        done
        print
        footer "${#rows} listening · only your own processes · stop one with Kill Port"
        """#),

        ToolboxSource("kill-port.sh", #"""
        #!/bin/zsh
        # @name: Kill Port
        # @description: Stops whatever is listening on the given ports (asks nicely first, then forces)
        # @arg ports: text -- One or more ports, like 3000, or 3000 8081

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Kill Port"
        # One field from the form or several words from a terminal: every port in them, commas allowed.
        ports=(${=${*//,/ }})
        (( $#ports )) || usage "Which port? Pass one or more." "e.g. 3000 8081"

        listeners() { reply=(${(f)"$(lsof -t -nP -iTCP:"$1" -sTCP:LISTEN 2>/dev/null)"}) }

        exit_code=0 stopped=0
        for port in $ports; do
          if [[ "$port" != <1-65535> ]]; then
            bad "$port  ${DIM}isn't a port number$RESET"
            exit_code=64
            continue
          fi
          listeners "$port"; pids=($reply)
          if (( ${#pids} == 0 )); then
            item "$port  ${DIM}nothing listening$RESET"
            continue
          fi
          names=()
          for pid in $pids; do names+=("$(ps -o comm= -p "$pid" | sed 's|.*/||') ($pid)"); done
          kill $pids 2>/dev/null
          sleep 1
          listeners "$port"
          how="stopped"
          if (( ${#reply} )); then kill -9 $reply 2>/dev/null; sleep 0.5; how="force-stopped"; fi
          listeners "$port"
          if (( ${#reply} )); then
            bad "$port  ${DIM}couldn't stop ${(j:, :)names}: it may belong to another user$RESET"
            exit_code=1
          else
            ok "$port  ${DIM}$how ${(j:, :)names}$RESET"
            (( stopped++ ))
          fi
        done
        print
        footer "$stopped of $#ports port(s) freed"
        exit $exit_code
        """#),

        ToolboxSource("localhost.sh", #"""
        #!/bin/zsh
        # @name: Localhost
        # @description: Your running dev servers: every port on this Mac that answers HTTP, with its status, page title and network address; pass a port to open it in the browser
        # @arg port?: number -- A port to open, like 3000 (default: list the servers running here)

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Localhost"
        \#(ToolboxSnippets.httpColour)
        \#(ToolboxSnippets.lanAddress)
        target="${1:-}"
        [[ -z "$target" || "$target" == <1-65535> ]] || usage "Pass a port to open, or nothing to list your servers." "e.g. 3000"

        probes=$(mktemp -d)
        trap 'rm -rf "$probes"' EXIT

        # probe <port>: "scheme code" in $probes/<port> and the page in <port>.body,
        # trying plain HTTP first, then HTTPS with a self-signed certificate.
        probe() {
          local scheme code
          for scheme in http https; do
            code=$(curl -sk -m 2 -o "$probes/$1.body" -w '%{http_code}' "$scheme://localhost:$1/" 2>/dev/null)
            [[ "$code" == 000 ]] && continue
            print -r -- "$scheme $code" > "$probes/$1"
            return 0
          done
          return 1
        }

        if [[ -n "$target" ]]; then
          probe "$target" || fail "Nothing answers HTTP on port $target." "Run it without a port to see your servers."
          read -r scheme code < "$probes/$target"
          open "$scheme://localhost:$target" || fail "Couldn't open $scheme://localhost:$target"
          kv Address "$scheme://localhost:$target"
          kv Status "$code"
          print
          footer "Opened in your default browser"
          exit 0
        fi

        # "port<TAB>process<TAB>address", once per port.
        listeners=(${(f)"$(lsof +c 0 -nP -iTCP -sTCP:LISTEN 2>/dev/null \
          | awk 'NR > 1 { port = $9; sub(/.*:/, "", port); print port "\t" $1 "\t" $9 }' \
          | sort -t$'\t' -k1,1n -u)"})
        # In parallel: a database or other non-web port can take the whole timeout.
        for entry in $listeners; do probe "${entry%%$'\t'*}" & done
        wait

        lan_address; lan=$REPLY
        servers=0
        for entry in $listeners; do
          IFS=$'\t' read -r port process address <<< "$entry"
          [[ -f "$probes/$port" ]] || continue
          read -r scheme code < "$probes/$port"
          http_colour $code; colour=$REPLY
          title=$(LC_ALL=C tr -d '\r\n' < "$probes/$port.body" 2>/dev/null | LC_ALL=C grep -o -i '<title[^>]*>[^<]*' | head -1 | sed 's/<[^>]*>//; s/&amp;/\&/g')
          # macOS's AirPlay Receiver takes port 5000 and 7000, a classic dev-server clash.
          [[ "$process" == ControlCenter ]] && title="AirPlay Receiver: turn off in System Settings > General > AirDrop & Handoff"
          clip "${process//\\x20/ }" 16; process=$REPLY
          clip "${title:-no title}" 40
          printf '   %s●%s  %s%-6s%s %-16s %s%-4s%s %s\n' "$colour" "$RESET" "$BOLD" "$port" "$RESET" "$process" "$colour" "$code" "$RESET" "$REPLY"
          if [[ "$address" == (\*|0.0.0.0|\[::\]):* && -n "$lan" ]]; then
            note "         $scheme://localhost:$port  ·  your network: $scheme://$lan:$port"
          else
            note "         $scheme://localhost:$port  ·  this Mac only"
          fi
          (( servers++ ))
        done

        others=$(( ${#listeners} - servers ))
        if (( servers == 0 )); then
          tip "No dev servers running. Start one, or serve a folder with Serve Folder."
          print
          footer "$others other listening port(s) don't speak HTTP · see Listening Ports"
          exit 0
        fi
        print
        footer "$servers server(s) · pass a port to open one · $others other port(s) aren't web servers"
        """#),

        ToolboxSource("port-check.py", #"""
        #!/usr/bin/env python3
        # @name: Port Check
        # @description: Is a host reachable on these ports? Open, closed or filtered, with how long it took. Exits 1 unless every port is open
        # @arg host: text -- A name or address, such as example.com or 192.168.1.20
        # @arg ports?: text = 80,443 -- Ports separated by commas, or ranges such as 8000-8003
        # @arg timeout?: number = 3 -- Seconds to wait for each port

        from __future__ import annotations

        import socket
        import time

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonArgs)


        def parse_ports(spec: str) -> list:
            ports = []
            for part in spec.replace(" ", "").split(","):
                if not part:
                    continue
                low, _, high = part.partition("-")
                if not low.isdigit() or (high and not high.isdigit()):
                    usage(f"'{part}' is not a port or a range.", "Example: 80,443,8000-8003")
                first, last = int(low), int(high or low)
                if not (1 <= first <= last <= 65535):
                    usage(f"'{part}' is outside 1-65535.")
                ports.extend(range(first, last + 1))
            if not ports:
                usage("Give me at least one port.", "Example: 80,443,8000-8003")
            if len(ports) > 64:
                usage("That is more than 64 ports.", "Check a few at a time.")
            return list(dict.fromkeys(ports))


        host = arg(1)
        if not host:
            usage("Give me a host to check.", "Example: example.com 443")
        ports = parse_ports(arg(2, "80,443"))
        try:
            timeout = min(max(float(arg(3, "3")), 0.2), 30)
        except ValueError:
            usage("The timeout must be a number of seconds.")

        try:
            address = socket.getaddrinfo(host, None, type=socket.SOCK_STREAM)[0][4][0]
        except OSError:
            fail(f"Couldn't find {host}.", "Check the spelling, and that you are online.", code=2)

        header("Port Check")
        kv("Host", host + (f"  {DIM}{address}{RESET}" if address != host else ""))
        print()
        open_count = 0
        for port in ports:
            try:
                service = socket.getservbyport(port)
            except OSError:
                service = ""
            started = time.monotonic()

            def detail(text: str) -> str:
                return f"{DIM}{text}{'  ' + service if service else ''}{RESET}"

            try:
                socket.create_connection((address, port), timeout=timeout).close()
                open_count += 1
                ok(f"{port:>5}  open      " + detail(f"{(time.monotonic() - started) * 1000:.0f} ms"))
            except ConnectionRefusedError:
                bad(f"{port:>5}  closed    " + detail("the host answered and nothing listens there"))
            except socket.timeout:
                warn(f"{port:>5}  filtered  " + detail(f"no answer in {timeout:g} s, often a firewall"))
            except OSError as error:
                bad(f"{port:>5}  error     " + detail(str(error.strerror or error)))
        print()
        (ok if open_count == len(ports) else warn)(f"{open_count} of {len(ports)} open")
        footer("Exits 0 only when every port is open, so it can come before another step")
        sys.exit(0 if open_count == len(ports) else 1)
        """#),

        ToolboxSource("wait-until-up.sh", #"""
        #!/bin/zsh
        # @name: Wait Until Up
        # @description: Tries a web address or host:port every few seconds until it answers, then tells you. For a deploy, a server that's starting or a VPN; it exits 1 if time runs out, so it can come before another step
        # @arg target: text -- A URL (https://example.com/health) or host:port (localhost:5432)
        # @arg timeout?: text = 10m -- How long to keep trying: 30s, 10m, 1h

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        header "Wait Until Up"
        target=${1:-}
        [[ -n $target ]] || usage "Say what to wait for." "A URL like https://example.com/health, or host:port like localhost:5432."
        if [[ $target == http(s|)://* ]]; then
          kind=url
        elif [[ $target =~ '^([^:/ ]+):([0-9]{1,5})$' ]] && (( match[2] >= 1 && match[2] <= 65535 )); then
          kind=port host=$match[1] port=$match[2]
        else
          usage "Not a URL or host:port: $target" "Use https://example.com/health or localhost:5432."
        fi
        parse_minutes ${2:-10m}; limit=$REPLY

        # Up means a 2xx or 3xx answer for a URL, and an accepted connection for a port.
        check() {
          if [[ $kind == url ]]; then
            REPLY=$(curl -s -o /dev/null -m 5 -w '%{http_code}' "$target" 2>/dev/null)
            [[ $REPLY == [23]?? ]]
          else
            nc -z -G 3 "$host" "$port" >/dev/null 2>&1 && REPLY=open || { REPLY=closed; return 1; }
          fi
        }

        notify() {
          osascript - "$1" >/dev/null 2>&1 <<'APPLESCRIPT'
        on run argv
          display notification (item 1 of argv) with title "Wait Until Up"
        end run
        APPLESCRIPT
          afplay /System/Library/Sounds/Glass.aiff >/dev/null 2>&1
        }

        kv Waiting "$target"
        duration $limit; kv "Gives up" "after $REPLY"
        print
        start=$EPOCHSECONDS last_said="" last_time=0
        while true; do
          if check; then
            waited=$(( EPOCHSECONDS - start ))
            [[ $kind == url ]] && answer="HTTP $REPLY" || answer="port open"
            duration $waited; ok "Up after $REPLY ${DIM}($answer)$RESET"
            (( waited >= 10 )) && notify "$target is up"
            footer "Checked every few seconds"
            exit 0
          fi
          waited=$(( EPOCHSECONDS - start ))
          if (( waited >= limit )); then
            duration $limit; bad "Still down after $REPLY ${DIM}(last answer: ${last_said:-none})$RESET"
            (( limit >= 10 )) && notify "$target is still down"
            footer "Try a longer timeout, or check the address"
            exit 1
          fi
          answer=$REPLY
          [[ $kind == url && ( -z $answer || $answer == 000 ) ]] && answer="no answer"
          if [[ $answer != $last_said ]] || (( EPOCHSECONDS - last_time >= 30 )); then
            clock $waited; note "$REPLY  $answer"
            last_said=$answer last_time=$EPOCHSECONDS
          fi
          (( waited < 30 )) && sleep 2 || sleep 5
        done
        """#),

        ToolboxSource("http-headers.sh", #"""
        #!/bin/zsh
        # @name: HTTP Headers
        # @description: Response headers for every redirect hop, plus DNS, connect, TLS and first-byte timings
        # @arg url: text -- The address, like example.com

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "HTTP Headers"
        \#(ToolboxSnippets.httpColour)
        url="${1:-}"
        [[ -n "$url" ]] || usage "Which address? Pass a URL or host." "e.g. example.com"
        if [[ "$url" != *://* ]]; then url="https://$url"; fi

        # The body goes to /dev/null: only headers and timings are kept.
        output=$(curl -sS -L --max-time 20 -D - -o /dev/null -w '\n%{url_effective}|%{num_redirects}' -- "$url" 2>&1) \
          || fail "Couldn't reach $url." "${output%%$'\n'*}"

        summary=${output##*$'\n'}
        final=${summary%%|*}
        redirects=${summary##*|}
        for line in "${(@f)${${output%$'\n'*}//$'\r'/}}"; do
          if [[ "$line" == HTTP/* ]]; then
            http_colour ${${line#* }%% *}; colour=$REPLY
            print
            print -r -- "   $colour●$RESET  $BOLD$line$RESET"
          elif [[ "$line" =~ '^[A-Za-z0-9-]+:' ]]; then
            printf '      %s%s:%s%s\n' "$DIM" "${line%%:*}" "$RESET" "${line#*:}"
          fi
        done

        # Timed on a fresh request to the final address: with redirects, curl's
        # connection timings would mix several connections.
        timings=$(curl -sS -o /dev/null --max-time 20 \
          -w '%{time_namelookup} %{time_connect} %{time_appconnect} %{time_starttransfer} %{time_total}' -- "$final" 2>/dev/null)
        read -r dns connect tls_done first total <<< "$timings"
        if [[ -n "${total:-}" ]] && (( total > 0 )); then
          section "Timings"
          (( tls_done > 0 )) && handshake_end=$tls_done || handshake_end=$connect
          for entry in "DNS:$dns" "Connect:$(( connect - dns ))" "TLS:$(( tls_done > 0 ? tls_done - connect : 0 ))" \
              "First byte:$(( first - handshake_end ))" "Total:$total"; do
            seconds=${entry#*:}
            bar $(( seconds / total )) 22 "$GRAD_COOL"
            printf '   %-11s %s%6.0f ms%s  %s\n' "${entry%%:*}" "$BOLD" $(( seconds * 1000 )) "$RESET" "$REPLY"
          done
        fi
        print
        footer "$redirects redirect(s) · final address $final"
        """#),

        ToolboxSource("http-timing.sh", #"""
        #!/bin/zsh
        # @name: HTTP Timing
        # @description: Where the time goes when a URL is slow: looking up the name, connecting, TLS, waiting for the server and downloading, over a few requests
        # @arg url: text -- The address to time, e.g. https://api.example.com/health
        # @arg runs?: number = 3 -- How many requests to make

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)
        \#(ToolboxSnippets.httpColour)

        header "HTTP Timing"
        url=${1:-}
        [[ -n $url ]] || usage "Give a URL to time." "e.g. https://example.com"
        [[ $url == *://* ]] || url="https://$url"
        runs=${2:-3}
        [[ $runs == <1-20> ]] || usage "Runs must be a number from 1 to 20."

        format='%{time_namelookup} %{time_connect} %{time_appconnect} %{time_starttransfer} %{time_total} %{http_code} %{size_download} %{remote_ip} %{http_version}'
        typeset -a dns connect tls wait transfer total
        for (( run = 1; run <= runs; run++ )); do
          line=$(curl -s -o /dev/null -m 30 -w "$format" "$url" 2>&1)
          fields=(${=line})
          if (( $#fields < 9 )) || [[ $fields[6] == 000 ]]; then
            fail "Couldn't reach $url" "Check the address, or whether you need a VPN."
          fi
          (( fields[3] > 0 )) && secure=$fields[3] || secure=$fields[2]
          dns+=$(( fields[1] * 1000 )); connect+=$(( (fields[2] - fields[1]) * 1000 ))
          tls+=$(( fields[3] > 0 ? (fields[3] - fields[2]) * 1000 : 0 ))
          wait+=$(( (fields[4] - secure) * 1000 )); transfer+=$(( (fields[5] - fields[4]) * 1000 ))
          total+=$(( fields[5] * 1000 ))
          code=$fields[6] size=$fields[7] address=$fields[8] version=$fields[9]
        done

        # The middle value, so one cold DNS lookup or a hiccup doesn't skew it.
        median() { local -a sorted=(${(n)@}); REPLY=$sorted[$(( ($#sorted + 1) / 2 ))] }
        median $total; slowest=$REPLY
        (( slowest > 0 )) || slowest=1

        http_colour $code; colour=$REPLY; human_bytes $size
        kv Address "$url"
        kv Answer "$colour$code$RESET ${DIM}· HTTP/$version · $address · $REPLY$RESET"
        section "Median of $runs"
        biggest="" biggest_ms=0
        (( slowest < 100 )) && places=1 || places=0
        for phase in "Name lookup:dns" "Connect:connect" "TLS:tls" "Server:wait" "Download:transfer"; do
          label=${phase%%:*} name=${phase#*:}
          median ${(P)name}; ms=$REPLY
          (( ms > biggest_ms )) && { biggest_ms=$ms; biggest=$label; }
          bar $(( ms / slowest )) 24 "$GRAD_COOL"
          printf "   %-11s %7.${places}f ms  %s\n" "$label" $ms "$REPLY"
        done
        printf "   %s%-11s %7.${places}f ms%s\n" "$BOLD" "Total" $slowest "$RESET"
        if (( runs > 1 )); then
          totals=(); for value in $total; do totals+=$(( int(value + 0.5) )); done
          note "Each request: ${(j:, :)totals} ms"
        fi

        print
        case $biggest in
          "Name lookup") (( biggest_ms > 100 )) && warn "Looking up the name is slow; another DNS server may help" || ok "Fast" ;;
          Connect) warn "Connecting takes longest: the server is far away or the network is slow" ;;
          TLS) warn "The TLS handshake takes longest; reusing connections (keep-alive) avoids paying it every time" ;;
          Server) (( biggest_ms > 200 )) && warn "The server takes ${biggest_ms%.*} ms to start answering: the time is spent on its side" || ok "The server answers quickly" ;;
          Download) warn "Downloading takes longest: the response is big or the connection is slow" ;;
        esac
        footer "Server is the wait between sending the request and the first byte back"
        """#),

        ToolboxSource("ssl-check.sh", #"""
        #!/bin/zsh
        # @name: SSL Certificate Check
        # @description: Issuer, expiry (with days left) and hostnames on a site's TLS certificate
        # @arg host: text -- The site, like example.com, or host:port

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "SSL Certificate Check"
        target="${1:-}"
        [[ -n "$target" ]] || usage "Which site? Pass a host, optionally with a port." "e.g. example.com or example.com:8443"
        target=${${target#*://}%%/*}
        host=${target%%:*}
        port=443
        if [[ "$target" == *:* ]]; then port=${target##*:}; fi

        cert=$(print | openssl s_client -connect "$host:$port" -servername "$host" 2>/dev/null | openssl x509 2>/dev/null)
        [[ -n "$cert" ]] || fail "Couldn't get a certificate from $host:$port." "There may be no TLS there, or the network blocked it."

        field() { print -r -- "$cert" | openssl x509 -noout "$1" | cut -d= -f2-; }

        expiry=$(field -enddate)
        days_left=$(( ($(date -j -f "%b %e %T %Y %Z" "$expiry" +%s 2>/dev/null) - EPOCHSECONDS) / 86400 ))
        kv Subject "$(field -subject)"
        kv Issuer "$(field -issuer)"
        kv "Valid from" "$(field -startdate)"
        kv Expires "$expiry"
        print
        if (( days_left < 0 )); then
          bad "Expired $(( -days_left )) days ago."
        elif (( days_left < 30 )); then
          warn "Expires in $days_left days: renew it soon."
        else
          ok "Valid for $days_left more days."
        fi

        hostnames=(${(f)"$(print -r -- "$cert" | openssl x509 -noout -text | grep -o 'DNS:[^,]*' | cut -c5-)"})
        section "Hostnames"
        for name in $hostnames; do item "$name"; done
        print
        footer "$host:$port · ${#hostnames} hostname(s)"
        # Fails once the certificate has expired, so other tools can check the result.
        exit $(( days_left < 0 ))
        """#),
    ]
}
