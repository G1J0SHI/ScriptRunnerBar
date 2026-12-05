extension ToolboxCatalog {
    static let xcode: [ToolboxSource] = [
        ToolboxSource("xcode-info.sh", #"""
        #!/bin/zsh
        # @name: Xcode Info
        # @description: Every Xcode on this Mac and which one is selected, with its Swift version, SDKs and simulator runtimes, so "which Xcode builds this?" has an answer

        \#(ToolboxSnippets.ui)

        header "Xcode Info"

        selected=$(xcode-select -p 2>/dev/null)
        [[ -n $selected ]] || fail "No developer tools are selected." "Install Xcode from the App Store, or the command line tools: xcode-select --install"
        kv Selected "${selected/#$HOME/~}"
        [[ $(xcrun swift --version 2>/dev/null) =~ 'Swift version ([0-9.]+)' ]] && kv Swift "$match[1]"

        section "Installed"
        apps=(/Applications/Xcode*.app(N) ~/Applications/Xcode*.app(N))
        (( $#apps )) || warn "No Xcode app, only the command line tools"
        for app in $apps; do
          version=$(defaults read "$app/Contents/Info" CFBundleShortVersionString 2>/dev/null)
          build=$(defaults read "$app/Contents/version" ProductBuildVersion 2>/dev/null)
          pad "${app:t:r}" 22
          line="$REPLY ${version:-?} ${DIM}${build:+($build)}$RESET"
          if [[ $selected == $app/* ]]; then ok "$line  ${GREEN}selected$RESET"; else item "$line"; fi
        done

        if [[ $selected != *.app/* ]]; then
          print
          warn "The command line tools are selected, so xcodebuild and the simulators won't work"
          footer "To use an Xcode instead: sudo xcode-select -s /Applications/Xcode.app"
          exit 0
        fi

        section "SDKs"
        sdks=(${(f)"$(xcodebuild -showsdks 2>/dev/null | awk -F'[ \t]+-sdk' '/-sdk/ && !/Simulator/ { sub(/^[ \t]+/, "", $1); print $1 }' | sort -u)"})
        if (( $#sdks )); then item "${(j:   :)sdks}"; else warn "xcodebuild couldn't list them; open Xcode once to finish installing"; fi

        section "Simulator runtimes"
        if xcrun --find simctl >/dev/null 2>&1; then
          runtimes=(${(f)"$(xcrun simctl list runtimes 2>/dev/null | grep -E '^[A-Za-z]+OS|^iOS|^visionOS')"})
          for runtime in $runtimes; do
            name=${runtime%% \(*} build=${${runtime#*\(}%%\)*}
            name+=" ${DIM}${build##* }$RESET"
            if [[ $runtime == *unavailable* ]]; then warn "$name ${DIM}unavailable$RESET"; else item "$name"; fi
          done
          (( $#runtimes )) || warn "None installed: Xcode › Settings › Components"
        fi
        print
        footer "To switch Xcode: sudo xcode-select -s /Applications/Xcode-NN.app (or pick one in Xcode › Settings › Locations)"
        """#),

        ToolboxSource("simulators.py", #"""
        #!/usr/bin/env python3
        # @name: Simulators
        # @description: Every simulator by runtime, booted ones first, with how much space each takes and the ones whose runtime is gone flagged
        # @arg filter?: text -- Only devices whose name or runtime contains this, e.g. iPhone or 18

        from __future__ import annotations

        import json
        import subprocess

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonArgs)

        FIND_SIMCTL = "xcrun --find simctl"


        def simctl_json(*args: str) -> dict:
            done = subprocess.run(["xcrun", "simctl", "list", "-j", *args], capture_output=True, text=True)
            if done.returncode != 0:
                fail("Couldn't list the simulators.", done.stderr.strip().splitlines()[-1] if done.stderr.strip() else "")
            return json.loads(done.stdout)


        def human(size: float) -> str:
            for unit in ("B", "KB", "MB", "GB", "TB"):
                if size < 1000 or unit == "TB":
                    return f"{size:.0f} {unit}" if unit == "B" or size >= 100 else f"{size:.1f} {unit}"
                size /= 1000
            return ""


        def runtime_name(identifier: str, names: dict) -> str:
            if identifier in names:
                return names[identifier]
            tail = identifier.rsplit(".", 1)[-1].split("-")
            return f"{tail[0]} {'.'.join(tail[1:])}".strip()


        def version_key(name: str) -> tuple:
            numbers = [int(part) for part in name.split()[-1].split(".") if part.isdigit()] if name.split() else []
            return (name.split()[0] if name.split() else "", [-n for n in numbers])


        if subprocess.run(FIND_SIMCTL.split(), capture_output=True).returncode != 0:
            fail("This needs Xcode's simctl, which isn't installed.", "Install Xcode, then select it: xcode-select -s /Applications/Xcode.app", code=69)

        wanted = arg(1).lower()
        names = {runtime["identifier"]: runtime["name"] for runtime in simctl_json("runtimes").get("runtimes", [])}
        by_runtime = simctl_json("devices").get("devices", {})

        header("Simulators")
        devices = []
        for identifier, entries in by_runtime.items():
            runtime = runtime_name(identifier, names)
            for device in entries:
                if wanted and wanted not in device["name"].lower() and wanted not in runtime.lower():
                    continue
                devices.append((runtime, device))
        if not devices:
            fail(f"No simulators match '{arg(1)}'." if wanted else "There are no simulators.", "Add one in Xcode › Window › Devices and Simulators.")

        booted = [(runtime, device) for runtime, device in devices if device.get("state") == "Booted"]
        section("Booted")
        for runtime, device in booted:
            ok(f"{device['name']}  {DIM}{runtime} · {device['udid']}{RESET}")
        if not booted:
            note("None running")

        total = 0
        gone = []
        for runtime in sorted({runtime for runtime, _ in devices}, key=version_key):
            section(runtime)
            for name, device in sorted((d["name"], d) for r, d in devices if r == runtime):
                size = device.get("dataPathSize") or 0
                total += size
                size_text = f"{DIM}{human(size)}{RESET}" if size else ""
                state = f"{GREEN}booted{RESET}" if device.get("state") == "Booted" else ""
                line = f"{clip(name, 40):<40} {size_text} {state}".rstrip()
                if device.get("isAvailable", True):
                    item(line)
                else:
                    gone.append(device)
                    warn(f"{line}  {DIM}{device.get('availabilityError', 'unavailable')}{RESET}")

        print()
        kv("Devices", f"{len(devices)}, {len(booted)} booted" + (f", {human(total)} on disk" if total else ""))
        if gone:
            warn(f"{len(gone)} can't run any more: their runtime was removed")
            footer("To remove only those: xcrun simctl delete unavailable")
        else:
            footer("Boot one from Xcode, or: open -a Simulator")
        """#),

        ToolboxSource("simulator-screenshot.sh", #"""
        #!/bin/zsh
        # @name: Simulator Screenshot
        # @description: Saves the booted iOS Simulator's screen to the Desktop and copies the image

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Simulator Screenshot"
        \#(ToolboxSnippets.errorDetail)
        \#(ToolboxSnippets.needDevTool)
        \#(ToolboxSnippets.bootedSimulator)
        need_dev_tool simctl
        need_booted_simulator; simulator=$REPLY

        file="$HOME/Desktop/Simulator $(date '+%Y-%m-%d at %H.%M.%S').png"
        # simctl narrates to stderr even on success; show it only on failure.
        output=$(xcrun simctl io booted screenshot "$file" 2>&1) || { error_detail "$output"; fail "Couldn't take the screenshot." "$REPLY"; }
        osascript -e "set the clipboard to (read (POSIX file \"$file\") as «class PNGf»)" >/dev/null 2>&1 \
          || warn "Saved, but couldn't copy it to the clipboard."

        kv Simulator "$simulator"
        kv Saved "~/Desktop/${file:t}"
        print
        footer "Saved to the Desktop and copied to the clipboard"
        """#),

        ToolboxSource("simulator-status-bar.sh", #"""
        #!/bin/zsh
        # @name: Clean Status Bar
        # @description: Gives every booted simulator the status bar App Store screenshots use (9:41, full battery and signal), or puts the real one back
        # @arg mode?: clean|reset = clean -- clean for screenshots, reset to undo

        \#(ToolboxSnippets.ui)

        header "Clean Status Bar"
        mode=${1:-clean}
        [[ $mode == (clean|reset) ]] || usage "Unknown mode '$mode'." "Use clean or reset."
        \#(ToolboxSnippets.errorDetail)
        \#(ToolboxSnippets.needDevTool)
        \#(ToolboxSnippets.bootedSimulator)
        need_dev_tool simctl
        need_booted_simulator

        devices=(${(f)"$(xcrun simctl list devices booted | sed -nE 's/^ +(.+) \(([0-9A-F-]{36})\) \(Booted\).*/\2 \1/p')"})
        for device in $devices; do
          udid=${device%% *} name=${device#* }
          if [[ $mode == clean ]]; then
            output=$(xcrun simctl status_bar $udid override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
              --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 2>&1)
          else
            output=$(xcrun simctl status_bar $udid clear 2>&1)
          fi
          if (( $? )); then error_detail "$output"; bad "$name ${DIM}$REPLY$RESET"; else ok "$name"; fi
        done
        print
        if [[ $mode == clean ]]; then footer "Run with reset to bring back the real clock and battery"; else footer "The real status bar is back"; fi
        """#),

        ToolboxSource("simulator-appearance.sh", #"""
        #!/bin/zsh
        # @name: Simulator Appearance
        # @description: Switches booted simulators between light and dark mode and sets their text size, to check Dynamic Type and dark mode quickly
        # @arg appearance?: toggle|dark|light|keep = toggle -- Light or dark mode
        # @arg size?: keep|default|smaller|bigger|xs|s|m|l|xl|xxl|xxxl|ax1|ax2|ax3|ax4|ax5 = keep -- Text size; ax1 to ax5 are the accessibility sizes

        \#(ToolboxSnippets.ui)

        header "Simulator Appearance"
        appearance=${1:-toggle} size=${2:-keep}
        typeset -A sizes=(default large smaller decrement bigger increment xs extra-small s small m medium l large
          xl extra-large xxl extra-extra-large xxxl extra-extra-extra-large ax1 accessibility-medium ax2 accessibility-large
          ax3 accessibility-extra-large ax4 accessibility-extra-extra-large ax5 accessibility-extra-extra-extra-large)
        [[ $appearance == (toggle|dark|light|keep) ]] || usage "Unknown appearance '$appearance'." "Use toggle, dark, light or keep."
        [[ $size == keep || -n ${sizes[$size]} ]] || usage "Unknown size '$size'." "Use keep, default, smaller, bigger, xs to xxxl, or ax1 to ax5."
        \#(ToolboxSnippets.needDevTool)
        \#(ToolboxSnippets.bootedSimulator)
        need_dev_tool simctl
        need_booted_simulator

        devices=(${(f)"$(xcrun simctl list devices booted | sed -nE 's/^ +(.+) \(([0-9A-F-]{36})\) \(Booted\).*/\2 \1/p')"})
        for device in $devices; do
          udid=${device%% *} name=${device#* }
          wanted=$appearance
          if [[ $wanted == toggle ]]; then
            [[ $(xcrun simctl ui $udid appearance 2>/dev/null) == dark ]] && wanted=light || wanted=dark
          fi
          [[ $wanted == keep ]] || xcrun simctl ui $udid appearance $wanted >/dev/null 2>&1
          [[ $size == keep ]] || xcrun simctl ui $udid content_size ${sizes[$size]} >/dev/null 2>&1
          now=$(xcrun simctl ui $udid appearance 2>/dev/null) text=$(xcrun simctl ui $udid content_size 2>/dev/null)
          ok "$name  ${DIM}${now:-unknown} mode · text ${text:-unknown}$RESET"
        done
        print
        footer "Back to normal: run with light and default"
        """#),

        ToolboxSource("simulator-open-link.sh", #"""
        #!/bin/zsh
        # @name: Open Link in Simulator
        # @description: Opens a URL or deep link in the booted Simulator; with no argument, the one on the clipboard
        # @arg url?: text -- A link like myapp://orders/42 or https://example.com (default: the one on the clipboard)

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.pasteInput)

        set -uo pipefail

        header "Open Link in Simulator"
        \#(ToolboxSnippets.errorDetail)
        \#(ToolboxSnippets.needDevTool)
        \#(ToolboxSnippets.bootedSimulator)
        need_dev_tool simctl

        url="${1:-$(paste_input)}"
        url="${url//[[:space:]]/}"
        if [[ "$url" != *:* ]]; then
          usage "No link given, and ${INPUT_NAME} doesn't hold one." "Pass one like myapp://orders/42, or copy it first."
        fi
        need_booted_simulator; simulator=$REPLY

        kv Simulator "$simulator"
        kv Link "$url"
        output=$(xcrun simctl openurl booted "$url" 2>&1) \
          || { error_detail "$output"; fail "The simulator couldn't open it." "Is an app that handles ${url%%:*}:// installed?" "$REPLY"; }
        print
        footer "Opened in the simulator"
        """#),

        ToolboxSource("simulator-push.sh", #"""
        #!/bin/zsh
        # @name: Send Push to Simulator
        # @description: Sends a test push notification to an app in the booted Simulator; uses clipboard JSON if it has an "aps" key
        # @arg bundle: text -- The app's bundle id, like com.example.app
        # @arg title?: text = Test notification -- The notification's title

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.pasteInput)

        set -uo pipefail

        header "Send Push to Simulator"
        \#(ToolboxSnippets.errorDetail)
        \#(ToolboxSnippets.needDevTool)
        \#(ToolboxSnippets.bootedSimulator)
        need_dev_tool simctl

        bundle="${1:-}"
        [[ -n "$bundle" ]] || usage "Which app? Pass its bundle id, and optionally a title." "e.g. com.example.app Order shipped"
        shift
        title="${*:-Test notification}"
        need_booted_simulator; simulator=$REPLY

        payload=$(mktemp -t push)
        trap 'rm -f "$payload"' EXIT
        clipboard=$(paste_input 2>/dev/null)
        if [[ "$clipboard" == *'"aps"'* ]]; then
          print -rn -- "$clipboard" > "$payload"
          payload_from="the JSON ${INPUT_WHERE}"
        else
          python3 -c 'import json, sys; print(json.dumps({"aps": {"alert": {"title": sys.argv[1], "body": "Test notification"}, "sound": "default", "badge": 1}}, indent=2))' "$title" > "$payload"
          payload_from="a sample payload (copy JSON with an \"aps\" key to send your own)"
        fi

        kv Simulator "$simulator"
        kv App "$bundle"
        section "Payload"
        block "$(<"$payload")"
        output=$(xcrun simctl push booted "$bundle" "$payload" 2>&1) \
          || { error_detail "$output"; fail "The push wasn't delivered." "$REPLY" "The app must be installed in this simulator and allowed to send notifications: open it once and accept the prompt." "A wrong bundle id fails the same way."; }
        print
        footer "Sent $payload_from"
        """#),

        ToolboxSource("simulator-app-folder.sh", #"""
        #!/bin/zsh
        # @name: Open App's Simulator Folder
        # @description: Opens an app's data folder (Documents, Library, UserDefaults…) in the booted Simulator
        # @arg bundle: text -- The app's bundle id, like com.example.app
        # @arg folder?: data|app = data -- Its data (Documents, Library, preferences) or the app itself

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Open App's Simulator Folder"
        \#(ToolboxSnippets.needDevTool)
        \#(ToolboxSnippets.bootedSimulator)
        need_dev_tool simctl

        bundle="${1:-}"
        kind="${2:-data}"
        if [[ -z "$bundle" || "$kind" != (data|app) ]]; then
          usage "Which app? Pass its bundle id, then data (the default) or app." "e.g. com.example.app data"
        fi
        need_booted_simulator; simulator=$REPLY
        folder=$(xcrun simctl get_app_container booted "$bundle" "$kind" 2>/dev/null) \
          || fail "$bundle isn't installed on $simulator." "Check the bundle id; xcrun simctl listapps booted lists the installed ones."

        kv Simulator "$simulator"
        kv App "$bundle"
        kv Folder "${folder/#$HOME/~}"
        open "$folder"
        print
        footer "Opened the app's $kind folder in Finder"
        """#),

        ToolboxSource("provisioning-profiles.py", #"""
        #!/usr/bin/env python3
        # @name: Provisioning Profiles
        # @description: Installed provisioning profiles with app ID, team, type and expiry, soonest first; add text to filter
        # @arg filter?: text -- Only profiles whose app id, team or name contains this

        from __future__ import annotations

        import glob
        import plistlib
        import subprocess
        from datetime import datetime, timezone

        \#(ToolboxSnippets.pythonUI)

        FOLDERS = [
            "~/Library/MobileDevice/Provisioning Profiles",
            "~/Library/Developer/Xcode/UserData/Provisioning Profiles",
        ]
        EXTENSIONS = ("*.mobileprovision", "*.provisionprofile")


        def decode(path: str) -> dict | None:
            result = subprocess.run(["security", "cms", "-D", "-i", path], capture_output=True)
            return plistlib.loads(result.stdout) if result.returncode == 0 and result.stdout else None


        def kind(profile: dict) -> str:
            if profile.get("ProvisionsAllDevices"):
                return "Enterprise"
            if profile.get("ProvisionedDevices"):
                return "Development" if profile.get("Entitlements", {}).get("get-task-allow") else "Ad Hoc"
            return "App Store"


        def display_name(profile: dict) -> str:
            name = profile.get("Name", "?")
            return "(managed by Xcode)" if name.startswith(("iOS Team Provisioning Profile", "Mac Team Provisioning Profile")) else name


        def app_id(profile: dict) -> str:
            full = profile.get("Entitlements", {}).get("application-identifier", "?")
            prefix = (profile.get("ApplicationIdentifierPrefix") or [""])[0]
            return full.removeprefix(prefix + ".")


        header("Provisioning Profiles")
        words = " ".join(sys.argv[1:]).lower()
        rows = []
        for folder in FOLDERS:
            for pattern in EXTENSIONS:
                for path in glob.glob(os.path.join(os.path.expanduser(folder), pattern)):
                    profile = decode(path)
                    if not profile:
                        continue
                    row = (profile["ExpirationDate"].replace(tzinfo=timezone.utc), display_name(profile), app_id(profile),
                           profile.get("TeamName", "?"), kind(profile))
                    if words in " ".join(row[1:]).lower():
                        rows.append(row)

        if not rows:
            if words:
                fail(f"No profile matches '{words}'.", "Run it without text to see them all.")
            fail("No provisioning profiles installed.", "Xcode downloads them when it signs an app; opening a .mobileprovision installs one.")

        now = datetime.now(timezone.utc)
        expired = soon = 0
        print(f"\n      {DIM}{'Name':<28} {'App ID':<28} {'Team':<18} {'Type':<11} Expires{RESET}")
        for expires, name, identifier, team, type_ in sorted(rows):
            days = (expires - now).days
            if days < 0:
                colour, status = RED, f"expired {-days}d ago"
                expired += 1
            elif days < 30:
                colour, status = AMBER, f"{expires:%Y-%m-%d} ({days}d left)"
                soon += 1
            else:
                colour, status = GREEN, f"{expires:%Y-%m-%d} {DIM}({days}d left){RESET}"
            print(f"   {colour}\u25cf{RESET}  {clip(name, 28):<28} {clip(identifier, 28):<28} {clip(team, 18):<18} {type_:<11} {status}")

        print()
        footer(f"{len(rows)} profiles · {expired} expired · {soon} expire within 30 days")
        """#),

        ToolboxSource("crash-reports.py", #"""
        #!/usr/bin/env python3
        # @name: Recent Crash Reports
        # @description: Which apps crashed lately, why, and the line in their own code where it happened, read from the reports macOS keeps
        # @arg app?: text -- Only this app (part of its name is enough)
        # @arg days?: number = 7 -- How far back to look
        # @arg folder?: folder -- Where the reports are (default: ~/Library/Logs/DiagnosticReports)

        from __future__ import annotations

        import json
        import time

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonArgs)

        RUNTIME_FAILURE = "Swift runtime failure: "


        def read_report(path: str):
            try:
                with open(path, encoding="utf-8", errors="replace") as handle:
                    first, _, rest = handle.read().partition("\n")
                head = json.loads(first)
                body = json.loads(rest) if rest.strip() else {}
            except (OSError, ValueError):
                return None
            if head.get("bug_type") not in ("309", "109") and "exception" not in body:
                return None
            return head, body


        def frames(body: dict) -> list:
            threads = body.get("threads") or []
            index = body.get("faultingThread", 0)
            return threads[index].get("frames", []) if 0 <= index < len(threads) else []


        def own_frame(body: dict):
            images = body.get("usedImages") or []
            own = {i for i, image in enumerate(images)
                   if image.get("path") == body.get("procPath") or image.get("name") == body.get("procName")}
            candidates = [f for f in frames(body) if f.get("imageIndex") in own and not f.get("symbol", "").startswith(RUNTIME_FAILURE)]
            located = [f for f in candidates if f.get("sourceFile")]
            return (located or candidates or [None])[0]


        def reason(body: dict) -> str:
            first = (frames(body) or [{}])[0].get("symbol", "")
            if first.startswith(RUNTIME_FAILURE):
                return first[len(RUNTIME_FAILURE):]
            for messages in (body.get("asi") or {}).values():
                if messages:
                    return str(messages[0]).strip()
            exception = body.get("exception") or {}
            return " ".join(part for part in (exception.get("type", ""), exception.get("signal", "")) if part) or "unknown"


        def ago(seconds: float) -> str:
            for size, unit in ((86400, "d"), (3600, "h"), (60, "min")):
                if seconds >= size:
                    return f"{int(seconds // size)} {unit} ago"
            return "just now"


        wanted = arg(1).lower()
        days_text = arg(2, "7")
        if not days_text.isdigit() or not 1 <= int(days_text) <= 365:
            usage("The number of days must be from 1 to 365.")
        folder = os.path.expanduser(arg(3, "~/Library/Logs/DiagnosticReports"))
        if not os.path.isdir(folder):
            fail(f"Not a folder: {tilde(folder)}")

        now = time.time()
        cutoff = now - int(days_text) * 86400
        reports = []
        for name in os.listdir(folder):
            path = os.path.join(folder, name)
            if not name.endswith(".ips") or os.path.getmtime(path) < cutoff:
                continue
            parsed = read_report(path)
            if parsed is None:
                continue
            head, body = parsed
            app = head.get("app_name") or head.get("name") or body.get("procName") or name.split("-")[0]
            if wanted and wanted not in app.lower():
                continue
            reports.append((os.path.getmtime(path), app, head, body, path))
        reports.sort(key=lambda report: report[0], reverse=True)

        header("Recent Crash Reports")
        kv("Looking at", f"the last {days_text} days" + (f", apps matching '{arg(1)}'" if wanted else ""))
        if not reports:
            print()
            ok("No crashes" + (f" of '{arg(1)}'" if wanted else ""))
            footer(f"Reports live in {tilde(folder)}")
            sys.exit(0)

        section("By app")
        counts = {}
        for _, app, _, _, _ in reports:
            counts[app] = counts.get(app, 0) + 1
        for app, count in sorted(counts.items(), key=lambda pair: -pair[1]):
            newest = next(report[0] for report in reports if report[1] == app)
            item(f"{clip(app, 30):<30} {count} crash{'es' if count != 1 else ''}  {DIM}last {ago(now - newest)}{RESET}")

        section("Newest")
        for when, app, head, body, path in reports[:8]:
            version = head.get("app_version", "")
            bad(f"{app} {version}  {DIM}{ago(now - when)}{RESET}".rstrip())
            note(f"   {clip(reason(body), 90)}")
            frame = own_frame(body)
            if frame:
                where = f"{frame['sourceFile']}:{frame['sourceLine']}" if frame.get("sourceFile") else ""
                note(f"   in {clip(frame.get('symbol', '?'), 60)}  {where}".rstrip())
            note(f"   {tilde(path)}")
        footer("Click a report to open it. Nothing here is sent anywhere")
        """#),

        ToolboxSource("switch-xcode.sh", #"""
        #!/bin/zsh
        # @name: Switch Xcode
        # @description: Picks which installed Xcode, or the command line tools, xcodebuild, swift and the simulators use; asks for your password to switch
        # @arg xcode?: text -- Part of a name or version, like 16.4, beta or tools (default: list them)

        \#(ToolboxSnippets.ui)

        header "Switch Xcode"
        selected=$(xcode-select -p 2>/dev/null)
        tools=/Library/Developer/CommandLineTools
        choices=() labels=()
        for app in /Applications/Xcode*.app(N) ~/Applications/Xcode*.app(N); do
          choices+=("$app/Contents/Developer")
          labels+=("${app:t:r} $(defaults read "$app/Contents/Info" CFBundleShortVersionString 2>/dev/null)")
        done
        if [[ -d $tools ]]; then choices+=("$tools"); labels+=("Command line tools"); fi
        (( $#choices )) || fail "No Xcode or command line tools are installed." "Install Xcode from the App Store, or run: xcode-select --install"

        wanted=${(L)1:-}
        if [[ -z $wanted ]]; then
          section "Installed"
          for index in {1..$#choices}; do
            if [[ $choices[index] == "$selected" ]]; then ok "$labels[index]  ${GREEN}selected$RESET"; else item "$labels[index]"; fi
          done
          print
          footer "Run it with part of a name or version, like 16.4 or tools, to switch"
          exit 0
        fi

        matches=()
        for index in {1..$#choices}; do
          if [[ $wanted == (tools|clt|cli|command*) ]]; then
            [[ $choices[index] == "$tools" ]] && matches+=($index)
          elif [[ ${(L)labels[index]} == *"$wanted"* ]]; then
            matches+=($index)
          fi
        done
        (( $#matches )) || fail "Nothing installed matches '$1'." "Run it with nothing to list what is."
        if (( $#matches > 1 )); then
          names=()
          for index in $matches; do names+=("$labels[index]"); done
          fail "'$1' matches ${#matches} of them." "${(j:, :)names}"
        fi

        dest=$choices[$matches[1]] label=$labels[$matches[1]]
        if [[ $dest == "$selected" ]]; then
          ok "$label is already selected"
          print
          footer "Nothing was changed"
          exit 0
        fi
        note "macOS asks for your password to switch."
        result=$(osascript -e 'on run argv' \
          -e 'do shell script "/usr/bin/xcode-select -s " & quoted form of item 1 of argv with administrator privileges' \
          -e 'end run' "$dest" 2>&1) || fail "Xcode wasn't switched." "${result:-The password prompt was cancelled.}"
        ok "$label is selected"
        [[ $(xcrun swift --version 2>/dev/null) =~ 'Swift version ([0-9.]+)' ]] && kv Swift "$match[1]"
        print
        footer "New builds, xcrun and simctl calls use it from now on"
        """#),
    ]
}
