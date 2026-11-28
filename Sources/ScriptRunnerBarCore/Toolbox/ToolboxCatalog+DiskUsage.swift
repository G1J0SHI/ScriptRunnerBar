extension ToolboxCatalog {
    /// Where the disk space went. These only measure: nothing here removes anything.
    static let diskUsage: [ToolboxScript] = [
        ToolboxScript(.system, "dev-caches.sh", #"""
        #!/bin/zsh
        # @name: Developer Caches
        # @description: How much space Xcode device support, simulator, SwiftPM, CocoaPods, npm, Yarn, Gradle, pip and Homebrew caches take; read-only

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "Developer Caches"
        # Xcode Archives are left out on purpose: they hold the dSYMs that
        # symbolicate crash reports. This only measures.
        caches=(
          "Xcode device support|$HOME/Library/Developer/Xcode/iOS DeviceSupport"
          "Simulator caches|$HOME/Library/Developer/CoreSimulator/Caches"
          "SwiftPM|$HOME/Library/Caches/org.swift.swiftpm"
          "CocoaPods|$HOME/Library/Caches/CocoaPods"
          "Carthage|$HOME/Library/Caches/org.carthage.CarthageKit"
          "npm|$HOME/.npm/_cacache"
          "Yarn|$HOME/Library/Caches/Yarn"
          "Gradle|$HOME/.gradle/caches"
          "pip|$HOME/Library/Caches/pip"
          "Homebrew downloads|$HOME/Library/Caches/Homebrew"
        )
        # "bytes|label|folder" for each cache that exists, biggest first.
        found=()
        total=0
        for entry in $caches; do
          folder="${entry#*|}"
          [[ -d "$folder" ]] || continue
          bytes=$(( $(du -sk "$folder" 2>/dev/null | cut -f1) * 1024 ))
          (( total += bytes ))
          found+=("$bytes|$entry")
        done
        found=(${(On)found})
        (( ${#found} )) || { ok "No developer caches on this Mac."; print; footer "Nothing to measure"; exit 0; }

        largest=${found[1]%%|*}
        (( largest > 0 )) || largest=1
        for entry in $found; do
          bytes=${entry%%|*} rest=${entry#*|}
          label=${rest%%|*} folder=${rest#*|}
          human_bytes $bytes; size=$REPLY
          bar $(( bytes * 1.0 / largest )) 14 "$GRAD_WARM"
          printf '   %s%9s%s  %s  %s\n' "$BOLD" "$size" "$RESET" "$REPLY" "$label"
        done

        human_bytes $total
        print
        footer "$REPLY in all · read-only: each tool can clear its own cache when you want the space back"
        """#),

        ToolboxScript(.system, "find-node-modules.sh", #"""
        #!/bin/zsh
        # @name: Find node_modules
        # @description: Lists node_modules folders by size, so you can see which projects take the space; read-only
        # @args: [folder]  (default: your home folder)

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        set -uo pipefail

        header "Find node_modules"
        folder="$HOME"
        (( $# )) && folder="$1"
        [[ -d "$folder" ]] || usage "Not a folder: $folder" "Pass the folder to search, e.g. ~/Code"

        note "Searching ${folder/#$HOME/~}…"
        print
        dirs=(${(f)"$(find "$folder" \( -path "$HOME/Library" -o -path "$HOME/.Trash" \) -prune -o -type d -name node_modules -prune -print 2>/dev/null)"})
        if (( ${#dirs} == 0 )); then
          ok "No node_modules folders found."
          print
          footer "Nothing to list"
          exit 0
        fi

        # "kilobytes<TAB>path", biggest first.
        sizes=(${(f)"$(du -sk $dirs 2>/dev/null | sort -rn)"})
        largest=${sizes[1]%%$'\t'*}
        (( largest > 0 )) || largest=1
        total=0
        for entry in $sizes; do
          kilobytes=${entry%%$'\t'*} dir=${entry#*$'\t'}
          (( total += kilobytes ))
          human_bytes $(( kilobytes * 1024 )); size=$REPLY
          bar $(( kilobytes * 1.0 / largest )) 14 "$GRAD_WARM"; gauge=$REPLY
          clip "${${dir:h}/#$HOME/~}" 44
          printf '   %s%9s%s  %s  %s\n' "$BOLD" "$size" "$RESET" "$gauge" "$REPLY"
        done

        human_bytes $(( total * 1024 )); total_text=$REPLY
        print
        plural ${#dirs} folder; count=$REPLY
        footer "$total_text in $count · read-only: remove a folder yourself, then reinstall with npm, yarn or pnpm"
        """#),
    ]
}
