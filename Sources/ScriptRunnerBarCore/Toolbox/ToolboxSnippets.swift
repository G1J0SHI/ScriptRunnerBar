/// Code pasted into several built-ins, so each still runs standalone. The shell
/// ones lean on the UI snippet's `usage` and `fail`, which every built-in includes first.
enum ToolboxSnippets {
    static let repoRoot = #"""
    root="${1:-}"
    if [[ -z "$root" ]]; then
      for candidate in ~/Code ~/Developer ~/Projects ~/dev ~/src ~/repos ~/workspace ~/git; do
        if [[ -d "$candidate" ]]; then root="$candidate"; break; fi
      done
    fi
    [[ -d "$root" ]] || usage "No folder to scan." "Pass the folder that holds your projects, e.g. ~/path/to/projects"
    """#

    static let gitDirs = #"""
    ${(f)"$(find "$root" -maxdepth 4 \( -name node_modules -o -path "$HOME/Library" \) -prune -o -name .git -print 2>/dev/null | sort)"}
    """#

    static let pythonClipboard = #"""
    import subprocess

    def paste() -> str:
        return subprocess.run(["pbpaste"], capture_output=True).stdout.decode("utf-8", "replace")

    def copy(text: str) -> None:
        subprocess.run(["pbcopy"], input=text.encode("utf-8"), check=True)
    """#

    static let needDevTool = #"""
    need_dev_tool() {
      xcrun --find "$1" >/dev/null 2>&1 && return 0
      fail_with 69 "This needs '$1', which isn't installed." \
        "Install Xcode from the App Store, or (for swift and git) the command line tools: xcode-select --install"
    }
    """#

    static let bootedSimulator = #"""
    need_booted_simulator() {
      REPLY=$(xcrun simctl list devices booted 2>/dev/null | awk -F' [(]' '/Booted/ { sub(/^ +/, "", $1); print $1; exit }')
      [[ -n $REPLY ]] || fail "No simulator is running." "Boot one from Xcode, then run this again."
    }
    """#

    static let lanAddress = #"""
    # The first Wi-Fi or Ethernet interface with an address, whichever this Mac uses.
    lan_address() {
      local interface
      for interface in $(ifconfig -l); do
        [[ $interface == en* ]] || continue
        REPLY=$(ipconfig getifaddr $interface 2>/dev/null)
        [[ -n $REPLY ]] && return 0
      done
      REPLY=""
    }
    """#

    static let copySecret = #"""
    copy_secret() {
      print -rn -- "$1" | osascript -l JavaScript -e '
        ObjC.import("AppKit")
        function run() {
          const input = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile
          const secret = $.NSString.alloc.initWithDataEncoding(input, $.NSUTF8StringEncoding)
          const board = $.NSPasteboard.generalPasteboard
          board.declareTypesOwner($(["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]), null)
          board.setStringForType(secret, "public.utf8-plain-text")
          board.setStringForType($(""), "org.nspasteboard.ConcealedType")
        }' 2>/dev/null || print -rn -- "$1" | pbcopy
    }
    """#

    static let pythonClipboardJSON = #"""
    import json

    def clipboard_json():
        text = paste()
        if not text.strip():
            fail("The clipboard is empty.", "Copy some JSON first.")
        try:
            return text, json.loads(text)
        except json.JSONDecodeError as error:
            fail("The clipboard isn't valid JSON.", str(error))
    """#

    static let httpColour = #"""
    http_colour() {
      case $1 in
        2*) REPLY=$GREEN ;;
        3*) REPLY=$CYAN ;;
        4*) REPLY=$AMBER ;;
        *) REPLY=$RED ;;
      esac
    }
    """#

    static let errorDetail = #"""
    error_detail() {
      setopt localoptions extendedglob
      local -a lines=("${(@f)1}")
      REPLY=${${(M)lines:#*[^[:space:]]*}[-1]}
      REPLY=${REPLY##[[:space:]]##}
    }
    """#
}
