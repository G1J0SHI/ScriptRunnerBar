extension ToolboxCatalog {
    /// Is the dev setup healthy, plus small daily helpers.
    static let dev: [ToolboxScript] = [
        ToolboxScript(.dev, "dev-doctor.sh", #"""
        #!/bin/zsh
        # @name: Dev Doctor
        # @description: One screen of your developer setup: Apple toolchain, languages, package managers, containers and cloud CLIs with versions, your git identity, GitHub CLI accounts and free disk. Run it before blaming your machine.

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)
        \#(ToolboxSnippets.macFacts)

        # Without the command line tools these are stubs that pop up an install
        # dialog when run, so they count as missing instead of being run.
        has_clt=0; xcode-select -p >/dev/null 2>&1 && has_clt=1
        readonly STUBS='/usr/bin/(git|python3|pip3|swift|swiftc|clang|make)'

        # version_of <tool> [command...]: the version number in REPLY and the
        # location in `where`. Returns 1 when the tool isn't really installed.
        version_of() {
          local tool=$1; shift
          where=$(command -v $tool 2>/dev/null) || return 1
          (( has_clt )) || [[ $where != ${~STUBS} ]] || return 1
          # macOS also ships a /usr/bin/java stub that asks to install a JDK.
          if [[ $tool == java ]] && ! /usr/libexec/java_home >/dev/null 2>&1; then return 1; fi
          local -a command=("$@"); (( $#command )) || command=($tool --version)
          local output=$("${command[@]}" 2>&1 | head -5)
          # swift prints its driver's version first; the language version is what matters.
          if [[ $output =~ 'Swift version ([0-9]+(\.[0-9]+)+)' ]]; then REPLY=$match[1]
          elif [[ $output =~ '[0-9]+(\.[0-9]+)+' ]]; then REPLY=$MATCH
          else REPLY=${${(f)output}[1]}
          fi
        }

        installed_row() {
          printf '   %s●%s  %-11s %s%-14s%s %s%s%s\n' "$GREEN" "$RESET" "$1" "$BOLD" "$2" "$RESET" "$DIM" "${3/#$HOME/~}" "$RESET"
        }

        warning_row() { printf '   %s●%s  %-11s %s\n' "$AMBER" "$RESET" "$1" "$2" }

        # Lined up with the tool rows, for facts that aren't a tool.
        info_row() { printf '   %s·%s  %-11s %s\n' "$DIM" "$RESET" "$1" "$2" }

        # A row per installed tool, then the missing ones together on one line.
        check_tools() {
          local tool; local -a missing=()
          for tool in "$@"; do
            case $tool in
              go) version_of go go version ;;
              java) version_of java java -version ;;
              kubectl) version_of kubectl kubectl version --client ;;
              *) version_of $tool ;;
            esac && installed_row $tool "$REPLY" "$where" || missing+=($tool)
          done
          if (( $#missing )); then note "not installed: ${(j:, :)missing}"; fi
        }

        header "Dev Doctor"

        section "Apple toolchain"
        if xcrun --find xcodebuild >/dev/null 2>&1; then
          info=$(xcodebuild -version 2>/dev/null)
          [[ $info =~ '[0-9]+(\.[0-9]+)+' ]] && xcode=$MATCH || xcode="?"
          build=${${(M)${(f)info}:#Build version*}#Build version }
          installed_row Xcode "$xcode${build:+ ($build)}" "$(xcode-select -p)"
        elif (( has_clt )); then
          warning_row Xcode "command line tools only · install Xcode for simulators and app builds"
        else
          warning_row Xcode "no developer tools · run: xcode-select --install"
        fi
        check_tools swift
        if xcrun --find simctl >/dev/null 2>&1; then
          info_row Simulators "$(xcrun simctl list devices booted 2>/dev/null | grep -c Booted) booted"
        fi

        section "Languages and package managers"
        check_tools node npm yarn pnpm bun deno python3 pip3 ruby gem pod go rustc cargo java gradle brew

        section "Containers and cloud"
        check_tools docker kubectl terraform aws gcloud

        section "Git"
        if version_of git; then
          installed_row git "$REPLY" "$where"
          name=$(git config --global user.name 2>/dev/null)
          email=$(git config --global user.email 2>/dev/null)
          if [[ -n $name && -n $email ]]; then
            info_row Identity "$name <$email>"
          else
            warning_row Identity "not set · git config --global user.name \"Your Name\", and user.email"
          fi
          branch=$(git config --global init.defaultBranch 2>/dev/null)
          info_row "New repos" "start on ${branch:-master (git's default)}"
        else
          note "git isn't installed · run: xcode-select --install"
        fi
        if version_of gh; then
          installed_row gh "$REPLY" "$where"
          # Only the account lines: never anything about tokens.
          accounts=(${(f)"$(gh auth status 2>&1 | sed -n -E 's/.*Logged in to ([^ ]+) (account|as) ([^ ]+).*/\3 on \1/p')"})
          if (( $#accounts )); then
            for account in $accounts; do info_row GitHub "$account"; done
          else
            warning_row GitHub "not logged in · run: gh auth login"
          fi
        fi

        section "Disk"
        disk_read
        total=$reply[1] avail=$reply[2]
        used=$(( (total - avail) * 100.0 / total ))
        disk_level $used; level=$REPLY
        human_bytes $avail; free_text=$REPLY
        human_bytes $total
        gauge_row "◫" "Disk" $used $level "$free_text free of $REPLY"

        print
        footer "Versions come from each tool's own --version · nothing is installed or changed"
        exit 0
        """#),

        ToolboxScript(.dev, "serve-folder.sh", #"""
        #!/bin/zsh
        # @name: Serve Folder
        # @description: A quick static web server for a folder until you press Stop; --lan lets other devices on your network see it
        # @args: <folder> [port] [--lan]

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Serve Folder"
        \#(ToolboxSnippets.lanAddress)
        folder=""
        port=8000
        bind=127.0.0.1
        for arg in "$@"; do
          case "$arg" in
            --lan) bind=0.0.0.0 ;;
            <1024-65535>) port=$arg ;;
            *) folder="$arg" ;;
          esac
        done
        [[ -d "$folder" ]] || usage "Which folder? Pass it, plus an optional port (1024-65535) and --lan." "e.g. ~/Sites/demo 8080 --lan"
        if lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1; then
          fail "Port $port is already in use." "Pass another port, or free it with Kill Port."
        fi

        kv Folder "${folder/#$HOME/~}"
        kv "This Mac" "http://localhost:$port"
        if [[ "$bind" == 0.0.0.0 ]]; then
          lan_address
          if [[ -n "$REPLY" ]]; then kv Network "http://$REPLY:$port"; fi
        else
          note "Only this Mac can see it; add --lan to share it on your network."
        fi
        print
        footer "Serving until you press Stop · requests appear below"
        exec python3 -u -m http.server "$port" --bind "$bind" --directory "$folder"
        """#),

        ToolboxScript(.dev, "secret-scan.py", #"""
        #!/usr/bin/env python3
        # @name: Secret Scanner
        # @description: Looks for API keys, tokens and private keys in a folder; values are masked in the report
        # @args: <folder>

        import re
        import subprocess

        \#(ToolboxSnippets.pythonUI)

        PATTERNS = [
            ("AWS access key ID", re.compile(r"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b")),
            ("Private key", re.compile(r"-----BEGIN (?:RSA |EC |DSA |OPENSSH |PGP )?PRIVATE KEY")),
            ("GitHub token", re.compile(r"\bgh[pousr]_[A-Za-z0-9]{36,}\b")),
            ("Slack token", re.compile(r"\bxox[abprs]-[A-Za-z0-9-]{10,}")),
            ("Google API key", re.compile(r"\bAIza[0-9A-Za-z_\-]{35}\b")),
            ("Stripe live key", re.compile(r"\bsk_live_[0-9A-Za-z]{20,}\b")),
            ("Hard-coded secret", re.compile(r"(?i)\b(?:api[_-]?key|secret|token|passw(?:or)?d)\b[\"']?\s*[:=]\s*[\"'][^\"'\s]{8,}[\"']")),
        ]
        SKIPPED = {".git", "node_modules", ".build", "DerivedData", "Pods", "venv", ".venv", "__pycache__"}
        MAX_BYTES = 1_000_000


        def candidate_files(root: str):
            tracked = subprocess.run(
                ["git", "-C", root, "ls-files", "--cached", "--others", "--exclude-standard"],
                capture_output=True, text=True,
            )
            if tracked.returncode == 0:  # a git repo: honour .gitignore
                for name in tracked.stdout.splitlines():
                    yield os.path.join(root, name)
                return
            for folder, subfolders, names in os.walk(root):
                subfolders[:] = [name for name in subfolders if name not in SKIPPED]
                for name in names:
                    yield os.path.join(folder, name)


        def mask(label: str, value: str) -> str:
            if label == "Private key":
                return value
            return value[:4] + "\u2022" * 8  # never print more than the first four characters


        header("Secret Scanner")
        if len(sys.argv) < 2 or not os.path.isdir(os.path.expanduser(sys.argv[1])):
            usage("Which folder? Pass the folder to scan.", "e.g. ~/Code/my-app")
        root = os.path.expanduser(sys.argv[1])
        note(f"Scanning {tilde(root)}\u2026")
        print()

        scanned = found = 0
        for path in candidate_files(root):
            try:
                if os.path.islink(path) or os.path.getsize(path) > MAX_BYTES:
                    continue
                with open(path, "rb") as file:
                    data = file.read()
            except OSError:
                continue
            if b"\0" in data[:8000]:
                continue
            scanned += 1
            for number, line in enumerate(data.decode("utf-8", "replace").splitlines(), 1):
                for label, pattern in PATTERNS:
                    match = pattern.search(line)
                    if match:
                        found += 1
                        bad(f"{os.path.relpath(path, root)}:{number}  {DIM}{label}{RESET}  {mask(label, match.group())}")

        if found:
            print()
            tip("Some may be false alarms. Rotate any real one: deleting it from the file doesn't remove it from git history.")
            print()
            footer(f"Scanned {scanned} files · {found} possible secrets")
            sys.exit(1)
        ok("No secrets found.")
        print()
        footer(f"Scanned {scanned} files")
        """#),

        ToolboxScript(.dev, "brew-status.sh", #"""
        #!/bin/zsh
        # @name: Homebrew Status
        # @description: Updates Homebrew's package list, then shows outdated packages and any problems brew doctor finds; read-only, it upgrades and removes nothing
        # @args: (none)

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Homebrew Status"
        command -v brew >/dev/null || fail "Homebrew isn't installed, or isn't on PATH." "Install it from https://brew.sh"

        section "Updating the package list"
        brew update --quiet 2>&1 | block

        section "Outdated"
        outdated=(${(f)"$(brew outdated --verbose 2>/dev/null)"})
        if (( ${#outdated} )); then
          for package in $outdated; do item "$package"; done
        else
          ok "Everything is up to date."
        fi

        section "Checking for problems"
        if doctor=$(brew doctor 2>&1); then
          ok "No problems found."
        else
          block "$doctor"
        fi

        print
        if (( ${#outdated} == 0 )); then
          footer "Up to date"
        else
          footer "${#outdated} outdated · read-only: run brew upgrade when you're ready"
        fi
        """#),
    ]
}
