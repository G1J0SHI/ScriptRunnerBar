extension ToolboxCatalog {
    /// Ports, DNS, HTTP and TLS checks.
    static let network: [ToolboxScript] = [
        ToolboxScript(.network, "listening-ports.sh", #"""
        #!/bin/zsh
        # @name: Listening Ports
        # @description: Every TCP port your processes are listening on, and who's behind it
        # @args: [filter]  e.g. node or 3000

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

        ToolboxScript(.network, "kill-port.sh", #"""
        #!/bin/zsh
        # @name: Kill Port
        # @description: Stops whatever is listening on the given ports (asks nicely first, then forces)
        # @args: <port> [more ports…]

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Kill Port"
        (( $# )) || usage "Which port? Pass one or more." "e.g. 3000 8081"

        listeners() { reply=(${(f)"$(lsof -t -nP -iTCP:"$1" -sTCP:LISTEN 2>/dev/null)"}) }

        exit_code=0 stopped=0
        for port in "$@"; do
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
        footer "$stopped of $# port(s) freed"
        exit $exit_code
        """#),

        ToolboxScript(.network, "localhost.sh", #"""
        #!/bin/zsh
        # @name: Localhost
        # @description: Your running dev servers: every port on this Mac that answers HTTP, with its status, page title and network address; pass a port to open it in the browser
        # @args: [port]  e.g. 3000 opens http://localhost:3000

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
        ToolboxScript(.network, "http-headers.sh", #"""
        #!/bin/zsh
        # @name: HTTP Headers
        # @description: Response headers for every redirect hop, plus DNS, connect, TLS and first-byte timings
        # @args: <url>  e.g. example.com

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

        ToolboxScript(.network, "dns-lookup.sh", #"""
        #!/bin/zsh
        # @name: DNS Lookup
        # @description: A, AAAA, CNAME, MX, NS and TXT records for a domain (or a URL's host)
        # @args: <domain> [nameserver]  e.g. example.com 1.1.1.1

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

        ToolboxScript(.network, "ssl-check.sh", #"""
        #!/bin/zsh
        # @name: SSL Certificate Check
        # @description: Issuer, expiry (with days left) and hostnames on a site's TLS certificate
        # @args: <host[:port]>  e.g. example.com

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

        ToolboxScript(.network, "flush-dns.sh", #"""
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
    ]
}
