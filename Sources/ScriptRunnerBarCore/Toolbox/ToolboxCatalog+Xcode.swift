extension ToolboxCatalog {
    /// Simulator shortcuts and the signing problem that bites most often.
    static let xcode: [ToolboxScript] = [
        ToolboxScript(.xcode, "simulator-screenshot.sh", #"""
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

        ToolboxScript(.xcode, "simulator-open-link.sh", #"""
        #!/bin/zsh
        # @name: Open Link in Simulator
        # @description: Opens a URL or deep link in the booted Simulator; with no argument, the one on the clipboard
        # @args: [url]  e.g. myapp://orders/42  (quote it if it has ? or &)

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Open Link in Simulator"
        \#(ToolboxSnippets.errorDetail)
        \#(ToolboxSnippets.needDevTool)
        \#(ToolboxSnippets.bootedSimulator)
        need_dev_tool simctl

        url="${1:-$(pbpaste)}"
        url="${url//[[:space:]]/}"
        if [[ "$url" != *:* ]]; then
          usage "No link given, and the clipboard doesn't hold one." "Pass one like myapp://orders/42, or copy it first."
        fi
        need_booted_simulator; simulator=$REPLY

        kv Simulator "$simulator"
        kv Link "$url"
        output=$(xcrun simctl openurl booted "$url" 2>&1) \
          || { error_detail "$output"; fail "The simulator couldn't open it." "Is an app that handles ${url%%:*}:// installed?" "$REPLY"; }
        print
        footer "Opened in the simulator"
        """#),

        ToolboxScript(.xcode, "simulator-push.sh", #"""
        #!/bin/zsh
        # @name: Send Push to Simulator
        # @description: Sends a test push notification to an app in the booted Simulator; uses clipboard JSON if it has an "aps" key
        # @args: <bundle id> [title]  e.g. com.example.app Order shipped

        \#(ToolboxSnippets.ui)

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
        clipboard=$(pbpaste 2>/dev/null)
        if [[ "$clipboard" == *'"aps"'* ]]; then
          print -rn -- "$clipboard" > "$payload"
          payload_from="the JSON on the clipboard"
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

        ToolboxScript(.xcode, "simulator-app-folder.sh", #"""
        #!/bin/zsh
        # @name: Open App's Simulator Folder
        # @description: Opens an app's data folder (Documents, Library, UserDefaults…) in the booted Simulator
        # @args: <bundle id> [data|app]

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

        ToolboxScript(.xcode, "provisioning-profiles.py", #"""
        #!/usr/bin/env python3
        # @name: Provisioning Profiles
        # @description: Installed provisioning profiles with app ID, team, type and expiry, soonest first; add text to filter
        # @args: [text to filter by]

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
    ]
}
