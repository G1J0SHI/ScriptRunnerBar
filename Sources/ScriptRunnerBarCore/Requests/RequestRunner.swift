import Foundation

/// The script every saved request runs through: `send-request.zsh <name> <curl
/// arguments…>`. It calls the real curl with those arguments, then shows the
/// status, timing, headers and body in the built-ins' shared look.
enum RequestRunner {
    static let filename = "send-request.zsh"

    static let contents = #"""
    #!/bin/zsh
    # @name: Send Request
    # @description: Sends a saved request with curl and shows the response.

    \#(ToolboxSnippets.ui)
    \#(ToolboxSnippets.uiFormat)
    \#(ToolboxSnippets.httpColour)
    \#(ToolboxSnippets.errorDetail)

    rgb 187 154 247; PURPLE=$REPLY
    # Longer bodies are cut in the output; the whole response is kept on disk.
    max_lines=400
    responses=~/Library/Caches/ScriptRunnerBar/Responses

    (( $# >= 2 )) || usage "Nothing to send" "Edit the request and paste a curl command into it."
    name=$1; shift

    work=$(mktemp -d -t scriptrunnerbar-request) || fail "Couldn't create a temporary folder"
    trap 'rm -rf -- "$work"' EXIT

    # --globoff: brackets in a URL (IPv6, JSON in a query) are sent, not expanded.
    curl --globoff --silent --show-error --dump-header "$work/headers" --output "$work/body" \
      --write-out '%{http_code}\t%{time_total}\t%{size_download}\t%{content_type}\t%{url_effective}\t%{method}\t%{num_redirects}' \
      "$@" >"$work/meta" 2>"$work/stderr"
    code=$?

    if (( code )); then
      error_detail "$(<"$work/stderr")"
      problem=${REPLY#curl: \(*\) }
      case $code in
        6) hint="Check the host name, and your VPN if it's an internal address." ;;
        7) hint="Nothing answered. Is the server running, and is the port right?" ;;
        28) hint="It timed out. Add --max-time 120 in Arguments to wait longer." ;;
        35|60) hint="The certificate couldn't be verified. For a local dev server only, add -k in Arguments." ;;
        *) hint="curl exit code $code: see EXIT CODES in man curl." ;;
      esac
      header "Response"
      fail_with $code "${problem:-curl failed with exit code $code}" "$hint"
    fi

    IFS=$'\t' read -r http_status seconds size content_type url method redirects <"$work/meta"

    # Every hop's headers are in the file, separated by blank lines; the last block is the answer.
    raw_headers=$(<"$work/headers")
    blocks=(${(ps:\n\n:)${raw_headers//$'\r'/}})
    header_lines=("${(@f)blocks[-1]}")

    reason_phrase() {
      case $1 in
        200) REPLY=OK ;; 201) REPLY=Created ;; 202) REPLY=Accepted ;; 204) REPLY="No Content" ;;
        301) REPLY="Moved Permanently" ;; 302) REPLY=Found ;; 304) REPLY="Not Modified" ;;
        307) REPLY="Temporary Redirect" ;; 308) REPLY="Permanent Redirect" ;;
        400) REPLY="Bad Request" ;; 401) REPLY=Unauthorized ;; 403) REPLY=Forbidden ;; 404) REPLY="Not Found" ;;
        405) REPLY="Method Not Allowed" ;; 409) REPLY=Conflict ;; 410) REPLY=Gone ;;
        415) REPLY="Unsupported Media Type" ;; 422) REPLY="Unprocessable Content" ;; 429) REPLY="Too Many Requests" ;;
        500) REPLY="Internal Server Error" ;; 502) REPLY="Bad Gateway" ;; 503) REPLY="Service Unavailable" ;;
        504) REPLY="Gateway Timeout" ;;
        *) REPLY="" ;;
      esac
    }

    # Keeps the full body where the user can open it, named after the request.
    save_body() {
      local extension=txt
      case $content_type in
        *json*) extension=json ;; *html*) extension=html ;; *xml*) extension=xml ;;
        image/png*) extension=png ;; image/jpeg*) extension=jpg ;; image/gif*) extension=gif ;;
        image/svg*) extension=svg ;; application/pdf*) extension=pdf ;;
        *) (( is_binary )) && extension=bin ;;
      esac
      mkdir -p -m 700 $responses
      local file="$responses/${${name//[^[:alnum:]._-]/-}[1,60]}.$extension"
      cp "$work/body" "$file"
      REPLY=${file/#$HOME/~}
    }

    # Indented, coloured JSON; fails (so the raw body is shown) without Python or on invalid JSON.
    pretty_json() {
      local python=${commands[python3]-}
      # Apple's /usr/bin/python3 only offers to install the developer tools until they're installed.
      [[ $python == /usr/bin/python3 ]] && ! xcode-select -p &>/dev/null && return 1
      [[ -n $python ]] || return 1
      KEY=$CYAN STRING=$GREEN NUMBER=$AMBER LITERAL=$PURPLE RESET=$RESET "$python" - "$1" <<'PY'
    import json, os, re, sys

    try:
        with open(sys.argv[1], encoding="utf-8", errors="replace") as body:
            data = json.load(body)
    except ValueError:
        sys.exit(1)

    colour = os.environ
    token = re.compile(r'("(?:\\.|[^"\\])*")(\s*:)?|\b(true|false|null)\b|(-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)')

    def paint(match):
        text, colon, literal, number = match.groups()
        if text:
            return (colour["KEY"] if colon else colour["STRING"]) + text + colour["RESET"] + (colon or "")
        if literal:
            return colour["LITERAL"] + literal + colour["RESET"]
        return colour["NUMBER"] + number + colour["RESET"]

    print(token.sub(paint, json.dumps(data, indent=2, ensure_ascii=False)))
    PY
    }

    # --- Summary ---------------------------------------------------------------------

    header "Response"
    print -r -- "   $BOLD$method$RESET  $url"

    reason=${${header_lines[1]#* }#* }
    [[ $reason == $http_status || -z $reason ]] && { reason_phrase $http_status; reason=$REPLY }
    http_colour $http_status; colour=$REPLY
    human_bytes $size; bytes=$REPLY
    if (( seconds < 1 )); then printf -v took '%.0f ms' $(( seconds * 1000 )); else printf -v took '%.2f s' $seconds; fi
    dot="  $DIM·$RESET  "
    summary="$colour$BOLD$http_status${reason:+ $reason}$RESET$dot$took$dot$bytes"
    [[ -n $content_type ]] && summary+="$dot${content_type%%;*}"
    (( redirects )) && { plural $redirects redirect; summary+="$dot$REPLY" }
    print -r -- "   $summary"

    # --- Headers ---------------------------------------------------------------------

    section "Headers"
    retry_after=""
    for line in "${(@)header_lines[2,-1]}"; do
      [[ $line == *:* ]] || continue
      [[ ${(L)line} == retry-after:* ]] && retry_after=${line#*:[[:space:]]}
      print -r -- "   $DIM${line%%:*}:$RESET ${line#*:[[:space:]]}"
    done

    # Anything curl printed itself: -v output, or warnings.
    if [[ -s $work/stderr ]]; then
      section "curl"
      block <"$work/stderr"
    fi

    # --- Body ------------------------------------------------------------------------

    section "Body"
    is_binary=0
    [[ -s $work/body && $(file -b --mime-encoding "$work/body") == binary ]] && is_binary=1

    # With -I, curl writes the headers where the body would go; a HEAD response has none.
    if [[ ! -s $work/body || $method == HEAD ]]; then
      note "No body"
    elif (( is_binary )); then
      save_body
      tip "Binary content, $bytes. Saved as $REPLY"
    else
      shown=$work/body
      first=$(LC_ALL=C tr -d ' \t\r\n' <"$work/body" | head -c 1)
      if [[ $content_type == *json* || $first == [{[] ]] && pretty_json "$work/body" >"$work/pretty"; then
        shown=$work/pretty
      fi
      total=$(( $(wc -l <"$shown") ))
      head -n $max_lines "$shown" | block
      if (( total > max_lines )); then
        save_body
        print
        note "$(( total - max_lines )) more lines not shown"
        tip "The whole response is in $REPLY"
      fi
    fi

    case $http_status in
      401|403) print; tip "Check the Authorization header or token: it may have expired." ;;
      404) print; tip "Check the URL path." ;;
      429) print; tip "Rate limited${retry_after:+. Try again after ${retry_after}s}." ;;
    esac
    print

    # A 4xx or 5xx marks the run as failed, so it stands out in the tabs and history.
    (( http_status < 400 ))
    """#
}

extension Script {
    /// A saved request: runs `RequestRunner` with the request's curl arguments.
    init(request: SavedRequest, cachedIn cache: URL, variables: [String: String] = [:]) {
        let curl = request.curl
        id = request.scriptID
        url = cache.appendingPathComponent(RequestRunner.filename)
        metadata = ScriptMetadata(
            name: request.name,
            description: curl.map { CurlCommand.summary(method: $0.method, url: Placeholders.fill($0.url, with: variables)) }
                ?? "Not a valid curl command: edit it to fix",
            argumentsHint: curl.flatMap { RequestInvocation.hint(for: $0, environment: variables) } ?? "More curl options, like -v"
        )
        shebang = "/bin/zsh"
        group = nil
        isExecutable = true
        builtIn = nil
        self.request = request
        requestVariables = variables
    }

    /// What to send for the arguments typed in the app, or nil if the command doesn't parse.
    public func requestInvocation(typed: String) -> RequestInvocation? {
        request?.curl.map { RequestInvocation(curl: $0, environment: requestVariables, typed: typed) }
    }
}
