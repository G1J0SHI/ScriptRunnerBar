// swiftlint:disable file_length
// One file per category on purpose: it is script text, not logic, and keeping a category together is the point.

extension ToolboxCatalog {
    static let dev: [ToolboxSource] = [
        // MARK: - One project

        ToolboxSource("project-commands.py", #"""
        #!/usr/bin/env python3
        # @name: Project Commands
        # @description: Everything you can run in a project and the exact command for it: package.json scripts, Make, just and Rake targets, fastlane lanes, Swift, Cargo, Go, Python and Docker
        # @arg project: repo -- The project to look at

        from __future__ import annotations

        import json
        import re

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonArgs)


        def read(name: str) -> str:
            try:
                with open(os.path.join(project, name), encoding="utf-8", errors="replace") as handle:
                    return handle.read()
            except OSError:
                return ""


        def first(*names: str) -> str:
            return next((name for name in names if os.path.isfile(os.path.join(project, name))), "")


        def described(lines: list, pattern: str, comment: str = "#") -> list:
            """Names matching `pattern` (group 1), each with the comment line above it, or `## text` after it."""
            found, previous = [], ""
            for line in lines:
                match = re.match(pattern, line)
                if match:
                    inline = line.split("##", 1)[1].strip() if "##" in line else ""
                    found.append((match.group(1), inline or previous))
                stripped = line.strip()
                previous = stripped.lstrip(comment).strip() if stripped.startswith(comment) else ""
            return found


        def node() -> list:
            text = read("package.json")
            if not text:
                return []
            try:
                scripts = json.loads(text).get("scripts") or {}
            except ValueError:
                return [("npm install", "package.json isn't valid JSON")]
            if first("pnpm-lock.yaml"):
                manager, run = "pnpm", "pnpm "
            elif first("yarn.lock"):
                manager, run = "yarn", "yarn "
            elif first("bun.lockb", "bun.lock"):
                manager, run = "bun", "bun run "
            else:
                manager, run = "npm", "npm run "
            return [(f"{manager} install", "dependencies")] + [(run + name, body) for name, body in scripts.items()]


        def make() -> list:
            name = first("Makefile", "makefile", "GNUmakefile")
            if not name:
                return []
            targets = described(read(name).splitlines(), r"^([A-Za-z0-9][A-Za-z0-9_./-]*)\s*:(?!=)")
            return [(f"make {target}", note) for target, note in targets if "%" not in target]


        def just() -> list:
            name = first("justfile", "Justfile", ".justfile")
            if not name:
                return []
            recipes = described(read(name).splitlines(), r"^@?([A-Za-z0-9_-]+)(?:\s+[^:]*)?:(?!=)")
            return [(f"just {recipe}", note) for recipe, note in recipes if recipe not in ("set", "alias", "export", "import")]


        def rake() -> list:
            if not first("Rakefile"):
                return []
            tasks, description = [], ""
            for line in read("Rakefile").splitlines():
                if re.match(r"\s*desc\s+['\"](.+)['\"]", line):
                    description = re.match(r"\s*desc\s+['\"](.+)['\"]", line).group(1)
                match = re.match(r"\s*task\s+:?([A-Za-z0-9_]+)", line)
                if match:
                    tasks.append((f"rake {match.group(1)}", description))
                    description = ""
            return tasks


        def fastlane() -> list:
            name = first("fastlane/Fastfile", "Fastfile")
            if not name:
                return []
            lanes, platform, description = [], "", ""
            for line in read(name).splitlines():
                if re.match(r"\s*platform\s+:(\w+)", line):
                    platform = re.match(r"\s*platform\s+:(\w+)", line).group(1) + " "
                if re.match(r"\s*desc\s+['\"](.+)['\"]", line):
                    description = re.match(r"\s*desc\s+['\"](.+)['\"]", line).group(1)
                match = re.match(r"\s*(?:private_)?lane\s+:(\w+)", line)
                if match and "private_lane" not in line:
                    lanes.append((f"fastlane {platform}{match.group(1)}", description))
                    description = ""
            return lanes


        def toolchains() -> list:
            commands = []
            if first("Package.swift"):
                commands += [("swift build", "Swift package"), ("swift test", "")]
                commands += [(f"swift run {name}", "executable") for name in
                             re.findall(r"\.executableTarget\(\s*name:\s*\"([^\"]+)\"", read("Package.swift"))]
            if first("Cargo.toml"):
                commands += [("cargo build", "Rust"), ("cargo test", ""), ("cargo run", "")]
            if first("go.mod"):
                commands += [("go build ./...", "Go"), ("go test ./...", "")]
            if first("pyproject.toml"):
                text = read("pyproject.toml")
                if first("uv.lock"):
                    commands += [("uv sync", "Python, uv"), ("uv run pytest", "")]
                elif "[tool.poetry]" in text:
                    commands += [("poetry install", "Python, Poetry"), ("poetry run pytest", "")]
                else:
                    commands += [("pip install -e .", "Python")]
                section_text = text.split("[project.scripts]", 1)[1].split("\n[", 1)[0] if "[project.scripts]" in text else ""
                commands += [(name, "entry point") for name in re.findall(r"^([A-Za-z0-9_-]+)\s*=", section_text, re.M)]
            if first("Gemfile"):
                commands += [("bundle install", "Ruby gems")]
            if first("Podfile"):
                commands += [("pod install", "CocoaPods")]
            return commands


        def xcode() -> list:
            names = sorted(os.listdir(project))
            workspaces = [n for n in names if n.endswith(".xcworkspace")]
            projects = [n for n in names if n.endswith(".xcodeproj")]
            chosen = workspaces or projects
            if not chosen:
                return []
            flag = "-workspace" if workspaces else "-project"
            return [("xed .", f"open {chosen[0]} in Xcode"), (f"xcodebuild -list {flag} \"{chosen[0]}\"", "list its schemes")]


        def docker() -> list:
            name = first("compose.yaml", "compose.yml", "docker-compose.yml", "docker-compose.yaml")
            commands = []
            if name:
                text = read(name).split("services:", 1)[1] if "services:" in read(name) else ""
                services = re.findall(r"^  ([A-Za-z0-9_.-]+):\s*$", text, re.M)
                commands += [("docker compose up", ", ".join(services[:6])), ("docker compose down", "")]
            if first("Dockerfile"):
                commands += [(f"docker build -t {os.path.basename(project).lower()} .", "Dockerfile")]
            return commands


        project = os.path.abspath(os.path.expanduser(arg(1)))
        if not arg(1):
            usage("Pick a project.", "Choose a repo from the list, or pass a folder.")
        if not os.path.isdir(project):
            fail(f"Not a folder: {tilde(project)}")

        groups = [("package.json", node()), ("Make", make()), ("just", just()), ("Rake", rake()), ("fastlane", fastlane()),
                  ("Build and test", toolchains()), ("Xcode", xcode()), ("Docker", docker())]
        groups = [(title, commands) for title, commands in groups if commands]

        header("Project Commands")
        note(tilde(project))
        if not groups:
            print()
            fail("No commands found.", "This looks for package.json, Makefile, justfile, Rakefile, Fastfile, Package.swift, Cargo.toml, go.mod, pyproject.toml and compose files.")
        width = min(max(len(command) for _, commands in groups for command, _ in commands), 34)
        for title, commands in groups:
            section(title)
            for command, detail in commands:
                item(f"{CYAN}{command:<{width}}{RESET}  {DIM}{clip(detail, 60)}{RESET}".rstrip())
        footer("Shown, not run. Copy one into a terminal, or make it a script")
        """#),

        ToolboxSource("project-open.sh", #"""
        #!/bin/zsh
        # @name: Open Project
        # @description: Opens a project in your editor, Xcode, Terminal or Finder; Xcode gets the workspace or project file
        # @arg project: repo -- The project to open
        # @arg in: VS Code|Cursor|Zed|Xcode|Terminal|Finder = VS Code -- Where to open it

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "Open Project"
        \#(ToolboxSnippets.projectFolder)
        where="${2:-VS Code}"

        # open_with <app name>: opens the folder, or says the app isn't installed.
        open_with() {
          open -Ra "$1" 2>/dev/null || fail "$1 isn't installed." "Pick another place to open it."
          open -a "$1" "${2:-$project}"
        }

        case "$where" in
          "VS Code") open_with "Visual Studio Code" ;;
          Cursor) open_with Cursor ;;
          Zed) open_with Zed ;;
          Terminal) open -a Terminal "$project" ;;
          Finder) open "$project" ;;
          Xcode)
            open -Ra Xcode 2>/dev/null || fail "Xcode isn't installed."
            target=(${(f)"$(find "$project" -maxdepth 2 -name '*.xcworkspace' -not -path '*.xcodeproj/*' -not -path '*/Pods/*' 2>/dev/null | sort)"})
            (( $#target )) || target=(${(f)"$(find "$project" -maxdepth 2 -name '*.xcodeproj' 2>/dev/null | sort)"})
            (( $#target )) || { [[ -f "$project/Package.swift" ]] && target=("$project/Package.swift"); }
            (( $#target )) || fail "No Xcode project, workspace or Package.swift in ${project/#$HOME/~}."
            open -a Xcode "${target[1]}"
            where="Xcode (${target[1]:t})"
            ;;
          *) usage "Don't know how to open in \"$where\"." "Choose one of the listed places." ;;
        esac

        ok "Opened ${project:t} in $where"
        footer "${project/#$HOME/~}"
        """#),

        ToolboxSource("todo-finder.sh", #"""
        #!/bin/zsh
        # @name: TODO Finder
        # @description: Every TODO, FIXME, HACK and XXX in a project, counted by tag, with clickable file:line paths
        # @arg project: repo -- The project to search

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail
        setopt extendedglob

        header "TODO Finder"
        \#(ToolboxSnippets.projectFolder)
        note "${project/#$HOME/~}"

        # git grep skips what .gitignore skips; a plain folder gets the usual build folders left out.
        if git -C "$project" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
          hits=("${(@f)$(git -C "$project" grep -nIw --untracked -E '(TODO|FIXME|HACK|XXX)' 2>/dev/null)}")
        else
          hits=("${(@f)$(cd "$project" && grep -rnIw -E '(TODO|FIXME|HACK|XXX)' \
            --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=build --exclude-dir=Pods \
            --exclude-dir=.build --exclude-dir=DerivedData --exclude-dir=venv . 2>/dev/null)}")
        fi
        hits=(${hits:#})

        if (( $#hits == 0 )); then
          print
          ok "Nothing to do here. No TODO, FIXME, HACK or XXX found."
          print
          exit 0
        fi

        typeset -A counts
        lines=()
        for hit in $hits; do
          file=${hit%%:*}; rest=${hit#*:}; number=${rest%%:*}; text=${rest#*:}
          file=${file#./}
          text=${text##[[:space:]]##}
          tag=TODO; [[ $text =~ '(TODO|FIXME|HACK|XXX)' ]] && tag=$match[1]
          (( counts[$tag]++ ))
          clip "$text" 90
          lines+=("   ${DIM}${${project}/#$HOME/~}/${file}:${number}${RESET}"$'\n'"      $REPLY")
        done

        section "By tag"
        for tag in TODO FIXME HACK XXX; do
          (( ${counts[$tag]:-0} )) && kv "$tag" "${counts[$tag]}"
        done

        section "Where"
        shown=${#lines}; (( shown > 200 )) && shown=200
        for entry in ${lines[1,$shown]}; do print -r -- "$entry"; done
        print
        plural $#hits "marker"
        (( $#hits > shown )) && REPLY="$REPLY, showing the first $shown"
        footer "$REPLY"
        """#),

        ToolboxSource("loc-count.sh", #"""
        #!/bin/zsh
        # @name: Lines of Code
        # @description: Lines and files per language in a project, biggest first (only text files; follows .gitignore in a repo)
        # @arg project: repo -- The project to count

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "Lines of Code"
        \#(ToolboxSnippets.projectFolder)
        note "${project/#$HOME/~}"

        # "path:count" for every text file; binary files are skipped by -I.
        if git -C "$project" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
          counts=$(git -C "$project" grep -I -c --untracked '' -- . 2>/dev/null)
        else
          counts=$(cd "$project" && grep -rIc '' --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=build \
            --exclude-dir=Pods --exclude-dir=.build --exclude-dir=DerivedData --exclude-dir=venv . 2>/dev/null)
        fi
        [[ -n "$counts" ]] || fail "No text files found in ${project/#$HOME/~}."

        table=$(print -r -- "$counts" | awk -F: '{
          n = $NF; path = $0; sub(/:[0-9]+$/, "", path)
          base = path; sub(/.*\//, "", base)
          ext = "(none)"
          if (base ~ /\./) { ext = base; sub(/.*\./, "", ext); ext = "." tolower(ext) }
          lines[ext] += n; files[ext]++
        } END { for (e in lines) printf "%d\t%d\t%s\n", lines[e], files[e], e }' | sort -rn)

        total_lines=0 total_files=0 top=0
        rows=("${(@f)table}")
        for row in $rows; do
          parts=("${(@ps:\t:)row}")
          (( total_lines += parts[1], total_files += parts[2] ))
          (( parts[1] > top )) && top=${parts[1]}
        done

        section "By language"
        shown=0
        for row in $rows; do
          (( shown++ >= 12 )) && break
          parts=("${(@ps:\t:)row}")
          width=$(( top > 0 ? parts[1] * 24 / top : 0 )); (( width < 1 )) && width=1
          (( parts[2] == 1 )) && noun=file || noun=files
          clip "${parts[3]}" 11
          printf '   %s%-11s%s %s%s%s%s %8s lines %s%5s %-5s%s\n' "$BOLD" "$REPLY" "$RESET" \
            "$CYAN" "${(l:$width::█:)${:-}}" "$TRACK" "${(l:$(( 24 - width ))::░:)${:-}}$RESET" \
            "${parts[1]}" "$DIM" "${parts[2]}" "$noun" "$RESET"
        done
        (( $#rows > 12 )) && note "and $(( $#rows - 12 )) smaller kinds"

        print
        plural $total_files file
        footer "${total_lines} lines in $REPLY"
        """#),

        ToolboxSource("env-diff.sh", #"""
        #!/bin/zsh
        # @name: Compare .env Files
        # @description: Which variables two .env files have, lack, or set differently. Names only: values are never printed
        # @arg left: file -- The first .env file
        # @arg right: file -- The second .env file

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "Compare .env Files"
        left="${1:-}" right="${2:-}"
        [[ -n "$left" && -n "$right" ]] || usage "Give two files to compare." "Example: env-diff.sh .env .env.example"
        left="${left/#\~/$HOME}" right="${right/#\~/$HOME}"
        [[ -f "$left" ]] || fail "Not a file: ${left/#$HOME/~}"
        [[ -f "$right" ]] || fail "Not a file: ${right/#$HOME/~}"
        note "${left/#$HOME/~}  ↔  ${right/#$HOME/~}"

        # KEY<tab>VALUE for every assignment; comments, blanks and a leading `export` are ignored.
        read_env() {
          awk '/^[[:space:]]*#/ || /^[[:space:]]*$/ { next } {
            line = $0; sub(/^[[:space:]]*export[[:space:]]+/, "", line)
            i = index(line, "="); if (i == 0) next
            key = substr(line, 1, i - 1); gsub(/^[[:space:]]+|[[:space:]]+$/, "", key)
            print key "\t" substr(line, i + 1)
          }' "$1"
        }

        typeset -A from_left from_right
        while IFS=$'\t' read -r key value; do from_left[$key]=$value; done < <(read_env "$left")
        while IFS=$'\t' read -r key value; do from_right[$key]=$value; done < <(read_env "$right")

        only_left=() only_right=() different=() same=0
        for key in ${(ko)from_left}; do
          if (( ${+from_right[$key]} )); then
            if [[ "${from_left[$key]}" == "${from_right[$key]}" ]]; then (( same++ )); else different+=($key); fi
          else
            only_left+=($key)
          fi
        done
        for key in ${(ko)from_right}; do (( ${+from_left[$key]} )) || only_right+=($key); done

        if (( $#only_left )); then section "Only in ${left:t}"; for key in $only_left; do warn "$key"; done; fi
        if (( $#only_right )); then section "Only in ${right:t}"; for key in $only_right; do warn "$key"; done; fi
        if (( $#different )); then section "Set differently"; for key in $different; do bad "$key"; done; fi

        print
        if (( $#only_left + $#only_right + $#different == 0 )); then
          ok "The same ${same} variables with the same values."
          print
        fi
        footer "${same} the same · ${#different} different · ${#only_left} only left · ${#only_right} only right"
        """#),

        ToolboxSource("outdated-deps.sh", #"""
        #!/bin/zsh
        # @name: Outdated Dependencies
        # @description: What is behind in a project, using whichever of npm, Bundler, CocoaPods, pip or Go it finds. Read-only
        # @arg project: repo -- The project to check

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "Outdated Dependencies"
        \#(ToolboxSnippets.projectFolder)
        note "${project/#$HOME/~}"
        cd "$project" || fail "Can't open ${project/#$HOME/~}."

        found=0
        indent() { sed 's/^/   /'; }

        # check <title> <tool> <command...>: runs it when the tool is installed and says what it found.
        check() {
          local title=$1 tool=$2; shift 2
          (( found++ ))
          section "$title"
          if ! command -v $tool >/dev/null 2>&1; then
            note "$tool isn't installed, so this was skipped."
            return
          fi
          local output; output=$("$@" 2>&1 | head -40)
          if [[ -n $output ]]; then print -r -- "$output" | indent; else ok "Everything is up to date."; fi
        }

        [[ -f package.json ]] && check "npm" npm npm outdated
        [[ -f Gemfile ]] && check "Bundler" bundle bundle outdated
        [[ -f Podfile ]] && check "CocoaPods" pod pod outdated
        [[ -f requirements.txt || -f pyproject.toml ]] && check "pip" python3 python3 -m pip list --outdated
        [[ -f go.mod ]] && check "Go modules" go go list -u -m -f '{{if .Update}}{{.Path}} {{.Version}} -> {{.Update.Version}}{{end}}' all
        if [[ -f Package.swift ]]; then
          (( found++ )); section "Swift packages"
          tip "In Xcode: File > Packages > Update to Latest Package Versions."
        fi

        print
        if (( found == 0 )); then
          tip "No package.json, Gemfile, Podfile, requirements.txt, go.mod or Package.swift here."
          print
          exit 0
        fi
        footer "Checked $found package $( (( found == 1 )) && print manager || print managers )"
        """#),

        ToolboxSource("secret-scan.py", #"""
        #!/usr/bin/env python3
        # @name: Secret Scanner
        # @description: Looks for API keys, tokens and private keys in a folder; values are masked in the report
        # @arg folder: folder -- The folder to scan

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

        // MARK: - This Mac's setup

        ToolboxSource("dev-doctor.sh", #"""
        #!/bin/zsh
        # @name: Dev Doctor
        # @description: One screen of your developer setup: Xcode and toolchains, languages, package managers, containers, cloud CLIs, your git identity, GitHub accounts and free disk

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

        ToolboxSource("brew-status.sh", #"""
        #!/bin/zsh
        # @name: Homebrew Status
        # @description: Updates Homebrew's package list, then shows outdated packages and any problems brew doctor finds; read-only, it upgrades and removes nothing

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

        ToolboxSource("path-inspect.sh", #"""
        #!/bin/zsh
        # @name: PATH Inspector
        # @description: Every folder on your PATH in search order: missing and duplicate entries, and tools installed in more than one place (and which one wins)

        \#(ToolboxSnippets.ui)

        header "PATH Inspector"
        note "The PATH this script was started with, which is what your scripts get"

        entries=(${(s.:.)PATH})
        typeset -A first_seen
        problems=0 index=0

        section "Search order"
        for entry in $entries; do
          index=$(( index + 1 ))
          folder=${entry%/}
          [[ -n $folder ]] || folder=$entry
          clip "${folder/#$HOME/~}" 48; pad "$REPLY" 48; label=$REPLY
          number=$(printf '%2d' $index)
          if [[ -z $entry ]]; then
            warn "$number  (empty entry, which means the current folder)"; problems=$(( problems + 1 ))
          elif [[ ! -d $folder ]]; then
            bad "$number  $label ${DIM}missing${RESET}"; problems=$(( problems + 1 ))
          elif (( ${+first_seen[$folder]} )); then
            warn "$number  $label ${DIM}already listed as #${first_seen[$folder]}${RESET}"; problems=$(( problems + 1 ))
          else
            first_seen[$folder]=$index
            programs=($folder/*(N-*))
            (( $#programs == 1 )) && noun=program || noun=programs
            ok "$number  $label ${DIM}$#programs $noun${RESET}"
          fi
        done

        section "Tools found in more than one place"
        shadowed=0
        typeset -A real
        for tool in python3 python pip3 node npm ruby java git swift brew make clang curl; do
          real=() winner="" others=()
          for found in ${(f)"$(whence -ap $tool 2>/dev/null)"}; do
            resolved=${found:A}
            (( ${+real[$resolved]} )) && continue
            real[$resolved]=1
            if [[ -z $winner ]]; then winner=$found; else others+=($found); fi
          done
          (( $#others )) || continue
          shadowed=$(( shadowed + 1 ))
          tip "$tool  runs ${winner/#$HOME/~}"
          for other in $others; do item "     also ${other/#$HOME/~}"; done
        done
        (( shadowed )) || ok "Nothing is installed twice"

        print
        if (( problems )); then
          (( problems == 1 )) && noun=entry || noun=entries
          warn "$problems $noun on the PATH need a look"
        else
          ok "The PATH is tidy"
        fi
        footer "Add folders in Settings → Environment, or change the order in ~/.zshrc"
        """#),

        ToolboxSource("env-inspect.sh", #"""
        #!/bin/zsh
        # @name: Environment Inspector
        # @description: The environment variables a script actually receives, with anything that looks like a secret hidden
        # @arg filter?: text -- Only variables whose name (or visible value) contains this

        \#(ToolboxSnippets.ui)

        setopt extendedglob
        filter=${1:-}
        header "Environment Inspector"
        note "As this run sees it: your login shell, plus anything set in Settings → Environment"

        secret_pattern='(#i)*(token|secret|passw|credential|private|auth|cookie|session|apikey|api_key|_key|signature)*'
        shown=0 hidden=0 total=0

        section "Variables"
        for name in ${(ko)parameters}; do
          [[ ${parameters[$name]} == scalar*export* && $name != _ ]] || continue
          total=$(( total + 1 ))
          value=${(P)name}
          if [[ $name == ${~secret_pattern} ]]; then
            [[ -z $filter || ${name:l} == *${filter:l}* ]] || continue
            hidden=$(( hidden + 1 ))
            marker=$AMBER display="${DIM}hidden, ${#value} characters${RESET}"
          else
            [[ -z $filter || ${name:l} == *${filter:l}* || ${value:l} == *${filter:l}* ]] || continue
            value=${value//$'\n'/⏎}
            clip "${value/#$HOME/~}" 62; display=$REPLY marker=$GREEN
          fi
          shown=$(( shown + 1 ))
          clip "$name" 28; pad "$REPLY" 28
          print -r -- "   $marker●$RESET  $REPLY $display"
        done

        (( shown )) || warn "Nothing matches${filter:+ \"$filter\"}"
        print
        ok "$shown of $total variables, $hidden hidden"
        footer "Names that look like tokens, keys or passwords are hidden; only their length is shown"
        """#),

        ToolboxSource("docker-status.sh", #"""
        #!/bin/zsh
        # @name: Docker Status
        # @description: Running containers, how many are stopped, and where Docker's disk space goes. Read-only

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "Docker Status"
        command -v docker >/dev/null 2>&1 || fail_with 69 "Docker isn't installed." "Install Docker Desktop, OrbStack or Colima."
        docker info >/dev/null 2>&1 || fail_with 69 "Docker isn't running." "Start Docker Desktop, OrbStack or Colima, then run this again."

        running=("${(@f)$(docker ps --format $'{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}' 2>/dev/null)}")
        running=(${running:#})
        stopped=$(docker ps -a --filter status=exited -q 2>/dev/null | wc -l | tr -d ' ')

        section "Running"
        if (( $#running == 0 )); then
          note "No containers are running."
        else
          for row in $running; do
            parts=("${(@ps:\t:)row}")
            clip "${parts[2]}" 28; image=$REPLY
            printf '   %s●%s  %-24s %-28s %s%s%s\n' "$GREEN" "$RESET" "${parts[1]}" "$image" "$DIM" "${parts[3]}" "$RESET"
            [[ -n "${parts[4]:-}" ]] && detail_line "${parts[4]}"
          done
        fi

        section "Disk"
        docker system df 2>/dev/null | sed 's/^/   /'

        print
        plural $#running container
        footer "$REPLY running · $stopped stopped"
        """#),

        // MARK: - Helpers

        ToolboxSource("serve-folder.sh", #"""
        #!/bin/zsh
        # @name: Serve Folder
        # @description: A quick static web server for a folder until you press Stop, optionally open to other devices on your network
        # @arg folder: folder -- The folder to serve
        # @arg port?: number = 8000 -- A port from 1024 to 65535
        # @arg lan?: flag -- Let other devices on your network open it too

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Serve Folder"
        \#(ToolboxSnippets.lanAddress)
        folder=""
        port=8000
        bind=127.0.0.1
        for arg in "$@"; do
          case "$arg" in
            "") ;;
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

        ToolboxSource("json-to-types.py", #"""
        #!/usr/bin/env python3
        # @name: JSON to Types
        # @description: Swift Codable structs or TypeScript interfaces for the JSON you copied, with nested objects named and optional fields worked out, put back on the clipboard
        # @arg language?: swift|typescript = swift -- What to write
        # @arg name?: text = Root -- The top-level type's name
        # @arg file?: file -- A JSON file to read instead of the clipboard (it is never changed)

        from __future__ import annotations

        import json
        import re

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonClipboard)

        \#(ToolboxSnippets.pythonArgs)

        \#(ToolboxSnippets.pythonSource)

        SWIFT_RESERVED = {"associatedtype", "class", "deinit", "enum", "extension", "func", "import", "init", "inout",
                          "let", "operator", "private", "protocol", "public", "static", "struct", "subscript", "typealias",
                          "var", "break", "case", "continue", "default", "defer", "do", "else", "fallthrough", "for",
                          "guard", "if", "in", "repeat", "return", "switch", "where", "while", "as", "catch", "false",
                          "is", "nil", "self", "super", "throw", "throws", "true", "try", "internal", "fileprivate", "open"}


        class Shape:
            def __init__(self) -> None:
                self.kinds = set()
                self.fields = {}
                self.present = {}
                self.objects = 0
                self.items = None

            def add(self, value) -> None:
                if value is None:
                    self.kinds.add("null")
                elif isinstance(value, bool):
                    self.kinds.add("bool")
                elif isinstance(value, int):
                    self.kinds.add("int")
                elif isinstance(value, float):
                    self.kinds.add("double")
                elif isinstance(value, str):
                    self.kinds.add("string")
                elif isinstance(value, list):
                    self.kinds.add("array")
                    self.items = self.items or Shape()
                    for element in value:
                        self.items.add(element)
                else:
                    self.kinds.add("object")
                    self.objects += 1
                    for key, child in value.items():
                        self.fields.setdefault(key, Shape()).add(child)
                        self.present[key] = self.present.get(key, 0) + 1


        def words(key: str) -> list:
            spaced = re.sub(r"([a-z0-9])([A-Z])", r"\1 \2", key)
            return [part for part in re.split(r"[^A-Za-z0-9]+", spaced) if part]


        def pascal(key: str) -> str:
            name = "".join(part[:1].upper() + part[1:] for part in words(key)) or "Value"
            return "_" + name if name[0].isdigit() else name


        def camel(key: str) -> str:
            name = pascal(key)
            name = name[:1].lower() + name[1:] if not name.startswith("_") else name
            return name


        def singular(name: str) -> str:
            if name.endswith("ies") and len(name) > 3:
                return name[:-3] + "y"
            if name.endswith("s") and not name.endswith("ss") and len(name) > 1:
                return name[:-1]
            return name + "Item"


        class Writer:
            def __init__(self, language: str) -> None:
                self.language = language
                self.blocks = []
                self.used = set()

            def unique(self, name: str) -> str:
                candidate, number = name, 2
                while candidate in self.used:
                    candidate, number = f"{name}{number}", number + 1
                self.used.add(candidate)
                return candidate

            def type_of(self, shape: Shape, name: str) -> str:
                kinds = shape.kinds - {"null"}
                swift = self.language == "swift"
                if kinds == {"object"}:
                    return self.model(shape, name)
                if kinds == {"array"}:
                    element = self.type_of(shape.items, singular(name)) if shape.items and shape.items.kinds else ("String" if swift else "unknown")
                    return f"[{element}]" if swift else (f"({element})[]" if " | " in element else f"{element}[]")
                if kinds <= {"int", "double"} and kinds:
                    return ("Double" if "double" in kinds else "Int") if swift else "number"
                simple = {"string": ("String", "string"), "bool": ("Bool", "boolean")}
                if len(kinds) == 1 and next(iter(kinds)) in simple:
                    return simple[next(iter(kinds))][0 if swift else 1]
                if not kinds:
                    return "String" if swift else "null"
                return "String" if swift else " | ".join(sorted({"string" if k == "string" else "number" if k in ("int", "double")
                                                                  else "boolean" if k == "bool" else "unknown" for k in kinds}))

            def model(self, shape: Shape, name: str) -> str:
                name = self.unique(pascal(name))
                lines, keys = [], []
                for key, child in shape.fields.items():
                    optional = "null" in child.kinds or shape.present.get(key, 0) < shape.objects
                    kind = self.type_of(child, key)
                    keys.append((key, camel(key)))
                    if self.language == "swift":
                        prop = camel(key)
                        prop = f"`{prop}`" if prop in SWIFT_RESERVED else prop
                        lines.append(f"    let {prop}: {kind}{'?' if optional else ''}")
                    else:
                        field = key if re.match(r"^[A-Za-z_$][A-Za-z0-9_$]*$", key) else json.dumps(key)
                        nullable = " | null" if "null" in child.kinds and child.kinds != {"null"} else ""
                        lines.append(f"  {field}{'?' if shape.present.get(key, 0) < shape.objects else ''}: {kind}{nullable};")
                if self.language == "swift":
                    if any(original != renamed for original, renamed in keys):
                        lines.append("")
                        lines.append("    enum CodingKeys: String, CodingKey {")
                        for original, renamed in keys:
                            case = f"`{renamed}`" if renamed in SWIFT_RESERVED else renamed
                            lines.append(f"        case {case}" + (f" = {json.dumps(original)}" if original != renamed else ""))
                        lines.append("    }")
                    block = [f"struct {name}: Codable {{", *lines, "}"]
                else:
                    block = [f"export interface {name} {{", *lines, "}"]
                self.blocks.append("\n".join(block))
                return name


        language = arg(1, "swift")
        if language not in ("swift", "typescript"):
            usage(f"Unknown language '{language}'.", "Use swift or typescript.")
        root_name = arg(2, "Root")
        text, source = read_source(arg(3))
        if not text.strip():
            fail("Nothing to read.", "Copy some JSON first, or pass a file.")
        try:
            data = json.loads(text)
        except ValueError as error:
            fail("That isn't valid JSON.", str(error))

        shape = Shape()
        shape.add(data)
        if shape.kinds - {"object", "array"}:
            fail("That JSON is a single value, so there is nothing to model.", "Copy an object or an array of objects.")
        writer = Writer(language)
        top = writer.type_of(shape, root_name)
        if "array" in shape.kinds:
            alias = writer.unique(pascal(root_name))
            writer.blocks.append(f"typealias {alias} = {top}" if language == "swift" else f"export type {alias} = {top};")
        code = "\n\n".join(reversed(writer.blocks)) + "\n"

        header("JSON to Types")
        kv("Language", "Swift" if language == "swift" else "TypeScript")
        kv("Types", str(len(writer.blocks)))
        print()
        block(code)
        if source == "clipboard":
            copy(code)
            ok("Copied")
        footer("Optional means missing or null in at least one object of the sample. Check it against the API's docs")
        """#),

        ToolboxSource("gitignore.py", #"""
        #!/usr/bin/env python3
        # @name: Gitignore Generator
        # @description: A .gitignore for the stacks you name (macOS, Xcode, Swift, Node, Python, Go, Rust, Java, JetBrains, VS Code), built offline; adds only what a project's file lacks
        # @arg stacks: text -- Space separated, like "macos xcode swift", or auto to detect them in the project
        # @arg project?: repo -- Add the missing lines to this project's .gitignore (default: copy the result to the clipboard)

        \#(ToolboxSnippets.pythonUI)
        \#(ToolboxSnippets.pythonClipboard)
        \#(ToolboxSnippets.pythonArgs)

        TEMPLATES = {
            "macos": [".DS_Store", ".AppleDouble", ".LSOverride", "._*", ".Spotlight-V100", ".Trashes"],
            "xcode": ["build/", "DerivedData/", "xcuserdata/", "*.xcuserstate", "*.xcscmblueprint", "*.moved-aside", "*.hmap",
                      "*.ipa", "*.dSYM.zip", "*.dSYM"],
            "swift": [".build/", ".swiftpm/", "Packages/"],
            "node": ["node_modules/", "dist/", "coverage/", ".npm/", "npm-debug.log*", "yarn-debug.log*", "yarn-error.log*",
                     "pnpm-debug.log*", ".env", ".env.*.local"],
            "python": ["__pycache__/", "*.py[cod]", ".venv/", "venv/", ".pytest_cache/", ".mypy_cache/", ".ruff_cache/",
                       "*.egg-info/", "dist/", "build/", ".env"],
            "go": ["/bin/", "*.test", "*.out", "coverage.txt"],
            "rust": ["target/", "**/*.rs.bk"],
            "java": ["*.class", "*.jar", ".gradle/", "build/", "target/", "out/"],
            "jetbrains": [".idea/", "*.iml"],
            "vscode": [".vscode/*", "!.vscode/extensions.json", "!.vscode/settings.json"],
        }
        ALIASES = {"mac": "macos", "osx": "macos", "ios": "xcode", "spm": "swift", "js": "node", "javascript": "node",
                   "typescript": "node", "ts": "node", "py": "python", "golang": "go", "kotlin": "java", "gradle": "java",
                   "maven": "java", "intellij": "jetbrains", "idea": "jetbrains", "code": "vscode"}
        MARKERS = [("Package.swift", "swift"), ("package.json", "node"), ("pyproject.toml", "python"),
                   ("requirements.txt", "python"), ("setup.py", "python"), ("go.mod", "go"), ("Cargo.toml", "rust"),
                   ("build.gradle", "java"), ("build.gradle.kts", "java"), ("pom.xml", "java"), (".idea", "jetbrains"),
                   (".vscode", "vscode")]
        CHOICES = f"Choose from: {', '.join(TEMPLATES)}"


        def detect(folder: str) -> list:
            names = os.listdir(folder)
            found = ["macos"] + (["xcode"] if any(name.endswith((".xcodeproj", ".xcworkspace")) for name in names) else [])
            return list(dict.fromkeys(found + [stack for marker, stack in MARKERS if marker in names]))


        def read_text(file: str) -> str:
            if not os.path.isfile(file):
                return ""
            with open(file, encoding="utf-8", errors="replace") as handle:
                return handle.read()


        header("Gitignore Generator")
        requested = [word.lower() for word in arg(1).replace(",", " ").split()]
        project = os.path.expanduser(arg(2))
        if project and not os.path.isdir(project):
            fail(f"Not a folder: {tilde(project)}")
        if not requested:
            usage("Name at least one stack.", f"{CHOICES}, or auto with a project")
        if requested == ["auto"]:
            if not project:
                usage("auto needs a project to look at.", "Pick a project, or name the stacks yourself")
            stacks = detect(project)
        else:
            stacks = list(dict.fromkeys(ALIASES.get(word, word) for word in requested))
        unknown = [stack for stack in stacks if stack not in TEMPLATES]
        if unknown:
            usage(f"Unknown: {', '.join(unknown)}.", CHOICES)

        seen = set()
        blocks = []
        for stack in stacks:
            fresh = [line for line in TEMPLATES[stack] if line not in seen]
            seen.update(fresh)
            if fresh:
                blocks.append((stack, fresh))
        kv("Stacks", ", ".join(stacks))

        if not project:
            text = "\n\n".join(f"# {stack}\n" + "\n".join(lines) for stack, lines in blocks) + "\n"
            copy(text)
            section("Result")
            block(text.rstrip())
            print()
            footer(f"{sum(len(lines) for _, lines in blocks)} lines, {COPIED}")
            sys.exit(0)

        target = os.path.join(project, ".gitignore")
        existing_text = read_text(target)
        existing = {line.strip() for line in existing_text.splitlines()}
        missing = [(stack, [line for line in lines if line not in existing]) for stack, lines in blocks]
        missing = [(stack, lines) for stack, lines in missing if lines]
        kv("File", tilde(target))
        print()
        if not missing:
            ok("It already ignores everything these stacks need")
            footer("Nothing was changed")
            sys.exit(0)

        lead = "" if not existing_text else ("\n" if existing_text.endswith("\n") else "\n\n")
        with open(target, "a", encoding="utf-8") as handle:
            handle.write(lead + "\n".join(f"# {stack}\n" + "\n".join(lines) + "\n" for stack, lines in missing))
        for stack, lines in missing:
            item(f"{CYAN}{stack}{RESET}  {clip(' '.join(lines), 56)}")
        print()
        ok(f"Added {sum(len(lines) for _, lines in missing)} lines to .gitignore")
        footer("Lines already there were left alone; files git already tracks stay tracked")
        """#),
    ]
}
