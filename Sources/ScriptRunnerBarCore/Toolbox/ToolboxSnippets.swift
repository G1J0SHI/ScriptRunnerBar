/// Code pasted into several built-ins, so each still runs standalone. The shell
/// ones lean on the UI snippet's `usage` and `fail`, which every built-in includes first.
enum ToolboxSnippets {
    static let repoRoot = #"""
    root="${1:-}"
    if [[ -z "$root" ]]; then
      for candidate in ${(s.:.)${\#(UserEnvironment.codeFoldersVariable):-}} \#(RepoDiscovery.defaultRootNames.map { "~/\($0)" }.joined(separator: " ")); do
        if [[ -d "$candidate" ]]; then root="$candidate"; break; fi
      done
    fi
    [[ -d "$root" ]] || usage "No folder to scan." "Pass the folder that holds your projects, or set Code folders in Settings."
    """#

    static let gitDirs = #"""
    ${(f)"$(find "$root" -maxdepth 4 \( -name node_modules -o -path "$HOME/Library" \) -prune -o -name .git -print 2>/dev/null | sort)"}
    """#

    static let projectFolder = #"""
    project="${1:-}"
    [[ -n "$project" ]] || usage "Pick a project." "Choose a repo from the list, or pass a folder."
    project="${project/#\~/$HOME}"
    [[ -d "$project" ]] || fail "Not a folder: ${project/#$HOME/~}"
    project="${project:A}"
    """#

    static let pythonClipboard = #"""
    import os
    import subprocess
    import sys

    PIPED = os.environ.get("SRB_INPUT") == "stdin"
    INPUT_NAME = "the piped text" if PIPED else "the clipboard"
    INPUT_WHERE = "in the piped text" if PIPED else "on the clipboard"
    COPIED = "shown here; the clipboard was left alone" if PIPED else "copied to the clipboard"

    def paste() -> str:
        if PIPED:
            return sys.stdin.read()
        return subprocess.run(["pbpaste"], capture_output=True).stdout.decode("utf-8", "replace")

    def copy(text: str) -> None:
        if PIPED:
            return
        subprocess.run(["pbcopy"], input=text.encode("utf-8"), check=True)
    """#

    static let pythonArgs = #"""
    def arg(position: int, default: str = "") -> str:
        value = sys.argv[position].strip() if len(sys.argv) > position else ""
        return value or default


    def words() -> list:
        """The arguments that were filled in. A form passes a skipped one as '' to keep the later ones in place."""
        return [word for word in sys.argv[1:] if word.strip()]
    """#

    static let pythonSource = #"""
    def read_source(argument: str):
        if argument:
            path = os.path.expanduser(argument)
            if not os.path.isfile(path):
                fail(f"Not a file: {tilde(path)}", "Pass a text file, or leave it empty to use the clipboard.")
            with open(path, encoding="utf-8", errors="replace") as handle:
                return handle.read(), "file"
        return paste(), "piped" if PIPED else "clipboard"
    """#

    static let pasteInput = #"""
    if [[ ${SRB_INPUT-} == stdin ]]; then
      INPUT_PIPED=1 INPUT_NAME="the piped text" INPUT_WHERE="in the piped text"
      COPIED="shown here; the clipboard was left alone"
    else
      INPUT_PIPED=0 INPUT_NAME="the clipboard" INPUT_WHERE="on the clipboard"
      COPIED="copied to the clipboard"
    fi
    paste_input() { if [[ ${SRB_INPUT-} == stdin ]]; then cat; else pbpaste; fi; }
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
            fail(f"{INPUT_NAME.capitalize()} is empty.", "Send output that has JSON in it." if PIPED else "Copy some JSON first.")
        try:
            return text, json.loads(text)
        except json.JSONDecodeError as error:
            fail(f"{INPUT_NAME.capitalize()} isn't valid JSON.", str(error))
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
