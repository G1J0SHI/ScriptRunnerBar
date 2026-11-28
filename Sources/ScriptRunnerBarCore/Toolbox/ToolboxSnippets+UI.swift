/// The shared look of the polished built-ins: zsh helpers, expanded into each script.
extension ToolboxSnippets {
    /// Colours, gradient titles, gauges, badges and aligned rows. Every UI script starts with it.
    static let ui = #"""
    # Shared look: colours, gradients, gauges, rows. Helpers hand results back
    # in REPLY instead of printing, so callers compose them without subshells.

    zmodload zsh/mathfunc zsh/zselect zsh/datetime

    # Apps launched from Finder get no LANG. Without a UTF-8 locale zsh counts
    # bytes, so gradients would split multi-byte glyphs, and pbcopy/pbpaste
    # would garble anything beyond ASCII.
    [[ ${LC_ALL:-${LC_CTYPE:-${LANG-}}} == *UTF-8* ]] || export LC_ALL=en_US.UTF-8

    # Live redraws only make sense in a terminal. ScriptRunnerBar keeps colours
    # but drops cursor movement, so it gets plain progressive lines instead.
    is_tty=0; [[ -t 1 ]] && is_tty=1

    if [[ -z ${NO_COLOR-} && $TERM != dumb ]]; then
      RESET=$'\e[0m' BOLD=$'\e[1m' DIM=$'\e[2m'
      rgb() { printf -v REPLY '\e[38;2;%d;%d;%dm' "$@" }
    else
      RESET='' BOLD='' DIM=''
      rgb() { REPLY='' }
    fi
    rgb 247 118 142; RED=$REPLY
    rgb 224 175 104; AMBER=$REPLY
    rgb 158 206 106; GREEN=$REPLY
    rgb 125 207 255; CYAN=$REPLY
    rgb 65 72 104;   TRACK=$REPLY
    LEVEL_COLORS=("$RED" "$AMBER" "$GREEN" "$CYAN")
    LEVEL_WORDS=(Poor Fair Good Great)

    # Gradients as "r g b r g b": start colour, end colour.
    readonly GRAD_TITLE="187 154 247 125 207 255"
    readonly GRAD_COOL="0 229 255 120 110 255"
    readonly GRAD_WARM="255 110 180 255 200 100"

    # --- Colour ------------------------------------------------------------------

    # Colour of step $1 of $2 along gradient $3.
    grad_at() {
      local -a c=(${=3})
      local t=$(( $2 > 1 ? ($1 - 1.0) / ($2 - 1) : 0.0 ))
      rgb $(( int(c[1] + (c[4] - c[1]) * t) )) \
          $(( int(c[2] + (c[5] - c[2]) * t) )) \
          $(( int(c[3] + (c[6] - c[3]) * t) ))
    }

    gradient_text() {
      local text=$1 out='' i
      for (( i = 1; i <= ${#text}; i++ )); do
        grad_at $i ${#text} "${2:-$GRAD_TITLE}"; out+="$REPLY${text[i]}"
      done
      REPLY="$BOLD$out$RESET"
    }

    # 0 Poor .. 3 Great. "up": higher is better, "down": lower is better.
    grade() {
      local direction=$1 value=$2 level=0 threshold
      for threshold in ${@:3}; do
        if [[ $direction == up ]]; then (( value >= threshold )) && (( level++ ))
        else (( value <= threshold )) && (( level++ ))
        fi
      done
      REPLY=$level
    }

    # Coloured dot plus a word: the level's own word unless $2 overrides it.
    badge() { REPLY="${LEVEL_COLORS[$1 + 1]}● ${2:-${LEVEL_WORDS[$1 + 1]}}$RESET" }

    # --- Gauges ------------------------------------------------------------------

    # A bar filled to fraction $1 (0..1), $2 cells wide, along gradient $3.
    # Eighth blocks keep small differences visible.
    bar() {
      local -a partial=(▏ ▎ ▍ ▌ ▋ ▊ ▉)
      local frac=$(( $1 < 0 ? 0.0 : $1 > 1 ? 1.0 : $1 )) width=$2
      local eighths=$(( int(frac * width * 8 + 0.5) ))
      local full=$(( eighths / 8 )) part=$(( eighths % 8 )) out='' i
      for (( i = 1; i <= full; i++ )); do grad_at $i $width "$3"; out+="$REPLY█"; done
      if (( part )); then
        grad_at $(( full + 1 )) $width "$3"; out+="$REPLY${partial[part]}"; (( full++ ))
      fi
      local rest=$(( width - full ))
      REPLY="$out$TRACK${(l:rest::░:)${:-}}$RESET"
    }

    # A one-line trend of the numbers given, scaled to the largest, along the
    # title gradient: sparkline 3 5 2 8 -> ▃▅▂█
    sparkline() {
      local -a ticks=(▁ ▂ ▃ ▄ ▅ ▆ ▇ █)
      local max=0 value out='' i=0
      for value in "$@"; do (( value > max )) && max=$value; done
      (( max > 0 )) || max=1
      for value in "$@"; do
        (( i++ ))
        grad_at $i $# "$GRAD_TITLE"
        out+="$REPLY${ticks[int(value * 7.0 / max) + 1]}"
      done
      REPLY="$out$RESET"
    }

    # --- Layout ------------------------------------------------------------------

    # Pads to a visible width in REPLY. ${(r:N:)} counts colour codes as
    # characters, which cuts coloured text short; this measures what shows.
    pad() {
      setopt localoptions extendedglob
      local plain=${(S)1//$'\e'\[[0-9;]##m/}
      local gap=$(( $2 - ${#plain} ))
      (( gap > 0 )) || gap=0
      REPLY="$1${(l:gap:: :)${:-}}"
    }

    # Cuts text to a width with an ellipsis, in REPLY.
    clip() { (( ${#1} > $2 )) && REPLY="${1[1,$2 - 1]}…" || REPLY=$1 }

    # One aligned row: icon colour, icon, label, value colour, value, then what
    # follows (a gauge or a badge). GAUGE_COLUMN is where that last part starts.
    readonly GAUGE_COLUMN=30
    row() {
      printf '   %s%s%s  %-10s %s%s%10s%s   %s\n' "$1" "$2" "$RESET" "$3" "$BOLD" "$4" "$5" "$RESET" "$6"
    }

    # A percentage gauge with a badge, and a dim detail line under it:
    # icon, label, percent, level, detail.
    gauge_row() {
      local pct=$3 level=$4 gauge mark
      bar $(( pct / 100.0 )) 22 "$GRAD_COOL"; gauge=$REPLY
      badge $level; mark=$REPLY
      grad_at 1 2 "$GRAD_COOL"
      row "$REPLY" "$1" "$2" "$LEVEL_COLORS[level + 1]" "$(( int(pct + 0.5) )) %" "$gauge  $mark"
      detail_line "$5"
    }

    # Dim text lined up under the gauges.
    detail_line() { [[ -z $1 ]] || printf '%s%s%s%s\n' "${(l:GAUGE_COLUMN:: :)${:-}}" "$DIM" "$1" "$RESET" }

    # A label and free-length text, for values too long for a gauge row.
    kv() { printf '   %s%-11s%s %s\n' "$DIM" "$1" "$RESET" "$2" }

    rule() { printf '   %s%s%s\n' "$TRACK" "${(l:64::─:)${:-}}" "$RESET" }

    # Spaced, gradient title over a rule: header "Mac Health".
    header() {
      local spaced=${(j: :)${(s::)${(U)1}}}
      print
      gradient_text "◆  $spaced"
      print -r -- "   $REPLY"
      rule
    }

    section() { print; print -r -- "   $BOLD$1$RESET" }

    note() { print -r -- "   $DIM$*$RESET" }

    footer() { rule; note "$@"; print }

    # One line per outcome, the same everywhere: done, needs attention, worth
    # knowing (or what to do next), failed, and a plain entry in a list.
    ok() { print -r -- "   $GREEN●$RESET  $*" }
    warn() { print -r -- "   $AMBER●$RESET  $*" }
    tip() { print -r -- "   $CYAN●$RESET  $*" }
    bad() { print -r -- "   $RED●$RESET  $*" }
    item() { print -r -- "   $DIM·$RESET  $*" }

    # Indents text in line with everything else: the arguments, or stdin as it
    # arrives, so a long command's output still streams.
    block() {
      local line
      if (( $# )); then
        for line in "${(@f)*}"; do print -r -- "   $line"; done
      else
        while IFS= read -r line || [[ -n $line ]]; do print -r -- "   $line"; done
      fi
    }

    # A red cross with the problem, dim tips under it, then exit: 1 for a
    # failure, 64 (EX_USAGE) when the arguments were wrong.
    fail_with() {
      local code=$1 tip; shift
      print -u2 -r -- ""
      print -u2 -r -- "   $RED$BOLD×  $1$RESET"
      shift
      for tip in "$@"; do print -u2 -r -- "      $DIM$tip$RESET"; done
      print -u2 -r -- ""
      exit $code
    }
    fail() { fail_with 1 "$@" }
    usage() { fail_with 64 "$@" }
    """#

    /// Sizes, plurals, clocks, durations, ages, and `parse_minutes` (25, 25m, 2h, 17:30).
    static let uiFormat = #"""
    # --- Formatting --------------------------------------------------------------

    human_bytes() {
      local -a units=(B KB MB GB TB)
      local size=$(( $1 * 1.0 )) i=1
      while (( size >= 1000 && i < $#units )); do size=$(( size / 1000 )); (( i++ )); done
      if (( i == 1 || size >= 100 )); then printf -v REPLY '%.0f %s' $size $units[i]
      else printf -v REPLY '%.1f %s' $size $units[i]
      fi
    }

    # plural 1 file -> "1 file", plural 3 file -> "3 files"
    plural() { (( $1 == 1 )) && REPLY="1 $2" || REPLY="$1 ${2}s" }

    # 75 -> 1:15, 3725 -> 1:02:05
    clock() {
      local s=$(( int($1) ))
      if (( s >= 3600 )); then printf -v REPLY '%d:%02d:%02d' $(( s / 3600 )) $(( s % 3600 / 60 )) $(( s % 60 ))
      else printf -v REPLY '%d:%02d' $(( s / 60 )) $(( s % 60 ))
      fi
    }

    # 90061 -> "1d 1h", 3700 -> "1h 1m", 59 -> "59s"
    duration() {
      local s=$(( int($1) ))
      if   (( s >= 86400 )); then REPLY="$(( s / 86400 ))d $(( s % 86400 / 3600 ))h"
      elif (( s >= 3600 ));  then REPLY="$(( s / 3600 ))h $(( s % 3600 / 60 ))m"
      elif (( s >= 60 ));    then REPLY="$(( s / 60 ))m"
      else REPLY="${s}s"
      fi
    }

    # Seconds since something -> "now", "5 min", "3 h", "12 d", "5 mo", "2 yr"
    age_text() {
      local s=$(( int($1) ))
      if   (( s < 60 ));          then REPLY=now
      elif (( s < 3600 ));        then REPLY="$(( s / 60 )) min"
      elif (( s < 86400 ));       then REPLY="$(( s / 3600 )) h"
      elif (( s < 60 * 86400 ));  then REPLY="$(( s / 86400 )) d"
      elif (( s < 730 * 86400 )); then REPLY="$(( s / 2592000 )) mo"
      else REPLY="$(( s / 31536000 )) yr"
      fi
    }

    # Seconds since something -> "just now", "5 min ago", "3 d ago"
    ago() {
      age_text $1
      [[ $REPLY == now ]] && REPLY='just now' || REPLY="$REPLY ago"
    }

    # "25" or "25m" -> 1500, "2h" -> 7200, "90s" -> 90, "17:30" -> seconds
    # until the next 17:30 (tomorrow's if it has passed). Fails on anything else.
    parse_minutes() {
      if [[ $1 =~ '^([0-9]{1,2}):([0-9]{2})$' ]]; then
        (( 10#$match[1] < 24 && 10#$match[2] < 60 )) || fail "Not a time of day: $1" "Use 24-hour time, like 17:30."
        local now_h now_m now_s
        strftime -s now_h %H $EPOCHSECONDS; strftime -s now_m %M $EPOCHSECONDS; strftime -s now_s %S $EPOCHSECONDS
        REPLY=$(( (10#$match[1] * 60 + 10#$match[2]) * 60 - (10#$now_h * 3600 + 10#$now_m * 60 + 10#$now_s) ))
        (( REPLY > 0 )) || (( REPLY += 86400 ))
        return
      fi
      case $1 in
        <1->|<1->m) REPLY=$(( ${1%m} * 60 )) ;;
        <1->h)      REPLY=$(( ${1%h} * 3600 )) ;;
        <1->s)      REPLY=${1%s} ;;
        *) fail "Not a duration: $1" "Use minutes (25), or 25m, 2h, 90s, or a time of day like 17:30." ;;
      esac
    }
    """#

    /// Active interfaces, their hardware port names, and VPN tunnels.
    static let uiNetwork = #"""
    # --- Network -------------------------------------------------------------------

    # VPN and other tunnel devices.
    readonly TUNNEL='(utun|ipsec|ppp)*'

    is_tunnel() { [[ $1 == ${~TUNNEL} ]] }

    # Hardware port name of a device: en0 -> Wi-Fi, en9 -> iPhone USB.
    port_name() {
      if is_tunnel $1; then REPLY='VPN tunnel'; return; fi
      REPLY=$(networksetup -listallhardwareports 2>/dev/null |
        awk -v dev="Device: $1" '/^Hardware Port:/ {sub(/^Hardware Port: /, ""); port = $0} $0 == dev {print port; exit}')
    }

    # Active interfaces, highest priority first, as an array in reply.
    active_interfaces() {
      reply=(${=$(scutil --nwi 2>/dev/null | awk -F': ' '/^Network interfaces:/ {print $2}')})
    }

    # "en9 (iPhone USB) through utun4 (VPN tunnel)", or "offline".
    connection_summary() {
      active_interfaces
      local -a ifaces=($reply) parts=() iface
      (( $#ifaces )) || { REPLY=offline; return }
      for iface in ${${ifaces:#${~TUNNEL}}[1]} ${${(M)ifaces:#${~TUNNEL}}[1]}; do
        port_name $iface; parts+=("$iface${REPLY:+ ($REPLY)}")
      done
      REPLY=${(j: through :)parts}
    }
    """#

    /// The same look for Python built-ins: colours, title, rule, status lines and `fail`.
    static let pythonUI = #"""
    # Shared look, matching the zsh built-ins line for line, so a Python tool
    # can't be told apart from a shell one.
    import os
    import sys

    # Apps launched from Finder get no UTF-8 locale, and a pipe would otherwise
    # hold output back instead of streaming it.
    sys.stdout.reconfigure(encoding="utf-8", line_buffering=True)
    sys.stderr.reconfigure(encoding="utf-8")
    _COLOUR = not os.environ.get("NO_COLOR") and os.environ.get("TERM") != "dumb"


    def _rgb(red: int, green: int, blue: int) -> str:
        return f"\x1b[38;2;{red};{green};{blue}m" if _COLOUR else ""


    RESET, BOLD, DIM = ("\x1b[0m", "\x1b[1m", "\x1b[2m") if _COLOUR else ("", "", "")
    RED, AMBER, GREEN, CYAN, TRACK = (_rgb(247, 118, 142), _rgb(224, 175, 104), _rgb(158, 206, 106),
                                      _rgb(125, 207, 255), _rgb(65, 72, 104))
    _TITLE = (187, 154, 247, 125, 207, 255)


    def rule() -> None:
        print(f"   {TRACK}{'─' * 64}{RESET}")


    def header(title: str) -> None:
        text = "◆  " + " ".join(title.upper())
        last = max(len(text) - 1, 1)
        out = ""
        for index, char in enumerate(text):
            step = index / last
            out += _rgb(*(int(_TITLE[c] + (_TITLE[c + 3] - _TITLE[c]) * step) for c in range(3))) + char
        print(f"\n   {BOLD}{out}{RESET}")
        rule()


    def section(title: str) -> None:
        print(f"\n   {BOLD}{title}{RESET}")


    def note(text: str) -> None:
        print(f"   {DIM}{text}{RESET}")


    def footer(text: str) -> None:
        rule()
        note(text)
        print()


    def kv(label: str, value: object) -> None:
        print(f"   {DIM}{label:<11}{RESET} {value}")


    def ok(text: str) -> None:
        print(f"   {GREEN}●{RESET}  {text}")


    def warn(text: str) -> None:
        print(f"   {AMBER}●{RESET}  {text}")


    def tip(text: str) -> None:
        print(f"   {CYAN}●{RESET}  {text}")


    def bad(text: str) -> None:
        print(f"   {RED}●{RESET}  {text}")


    def item(text: str) -> None:
        print(f"   {DIM}·{RESET}  {text}")


    def block(text: str) -> None:
        for line in text.splitlines() or [""]:
            print(f"   {line}")


    def clip(text: str, width: int) -> str:
        return text if len(text) <= width else text[:width - 1] + "…"


    def tilde(path: str) -> str:
        home = os.path.expanduser("~")
        return "~" + path[len(home):] if path == home or path.startswith(home + os.sep) else path


    def fail(message: str, *tips: str, code: int = 1) -> None:
        sys.stdout.flush()
        lines = ["", f"   {RED}{BOLD}×  {message}{RESET}", *(f"      {DIM}{tip}{RESET}" for tip in tips), ""]
        print("\n".join(lines), file=sys.stderr)
        sys.exit(code)


    def usage(message: str, *tips: str) -> None:
        fail(message, *tips, code=64)
    """#
}
