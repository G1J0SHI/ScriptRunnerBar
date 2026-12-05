// swiftlint:disable file_length
// One file per category on purpose: it is script text, not logic, and keeping a category together is the point.

extension ToolboxCatalog {
    static let files: [ToolboxSource] = [
        // MARK: - Inspecting

        ToolboxSource("file-info.sh", #"""
        #!/bin/zsh
        # @name: File Info
        # @description: Everything about one file or app: what it really is, size, dates, permissions, where it was downloaded from, quarantine, code signature and checksum
        # @arg path: file -- The file, folder or app to inspect

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        header "File Info"
        target=${1:-}
        [[ -n $target ]] || usage "Pick a file." "Choose one, or pass its path."
        target=${target/#\~/$HOME}
        [[ -e $target ]] || fail "Not found: ${target/#$HOME/~}"
        target=${target:A}

        kv Path "${target/#$HOME/~}"
        kind=$(mdls -raw -name kMDItemKind "$target" 2>/dev/null)
        [[ -z $kind || $kind == "(null)" ]] && kind=""
        kv Kind "${kind:-$(file -b "$target" | cut -c1-70)}"
        if [[ -d $target ]]; then bytes=$(( $(du -sk "$target" 2>/dev/null | cut -f1) * 1024 )); else bytes=$(stat -f %z "$target"); fi
        human_bytes $bytes
        kv Size "$REPLY ${DIM}($bytes bytes)$RESET"
        kv Created "$(stat -f %SB -t '%Y-%m-%d %H:%M' "$target")"
        kv Modified "$(stat -f %Sm -t '%Y-%m-%d %H:%M' "$target")"
        kv Access "$(stat -f '%Sp  %OLp  %Su:%Sg' "$target")"

        section "Origin"
        sources=(${(f)"$(mdls -raw -name kMDItemWhereFroms "$target" 2>/dev/null | grep -o '"[^"]*"' | tr -d '"')"})
        for source in $sources; do item "Downloaded from $source"; done
        quarantine=$(xattr -p com.apple.quarantine "$target" 2>/dev/null)
        if [[ -n $quarantine ]]; then
          parts=("${(@s:;:)quarantine}")
          when=""; [[ $parts[2] =~ '^[0-9a-fA-F]+$' ]] && strftime -s when '%Y-%m-%d %H:%M' $(( 16#$parts[2] ))
          warn "Quarantined${parts[3]:+ by $parts[3]}${when:+ on $when}: macOS checks it before the first open"
        fi
        (( $#sources )) || [[ -n $quarantine ]] || note "Not downloaded, or the browser didn't record where from"
        attributes=(${(f)"$(xattr "$target" 2>/dev/null)"})
        (( $#attributes )) && item "Extended attributes: ${DIM}${(j:, :)attributes}$RESET"

        if [[ $target == *.app || $(file -b "$target") == *Mach-O* ]]; then
          section "Signature"
          details=$(codesign -dv --verbose=2 "$target" 2>&1)
          if [[ $details == *"not signed"* ]]; then
            bad "Not signed"
          else
            authority=${${(M)${(f)details}:#Authority=*}[1]#Authority=}
            team=${${(M)${(f)details}:#TeamIdentifier=*}[1]#TeamIdentifier=}
            [[ $team == "not set" ]] && team=""
            if codesign --verify --strict "$target" >/dev/null 2>&1; then ok "Signed by ${authority:-an ad-hoc signature}${team:+ ${DIM}(team $team)$RESET}"
            else bad "Signature is broken: the file changed after it was signed"; fi
            assessment=$(spctl --assess --type execute "$target" 2>&1)
            [[ $target == *.app ]] && { [[ $? == 0 ]] && ok "Gatekeeper allows it" || warn "Gatekeeper would block it ${DIM}${assessment##*: }$RESET"; }
          fi
        fi

        if [[ -f $target ]] && (( bytes < 2000000000 )); then
          section "Checksum"
          item "SHA-256 $(shasum -a 256 "$target" | cut -d' ' -f1)"
        fi
        print
        footer "Nothing was changed. To trust a quarantined download: xattr -d com.apple.quarantine <path>"
        """#),

        ToolboxSource("file-diff.sh", #"""
        #!/bin/zsh
        # @name: Compare Two Files
        # @description: A coloured line-by-line diff of any two text files, with a count of what changed
        # @arg left: file -- The original file
        # @arg right: file -- The changed file

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)
        \#(ToolboxSnippets.needDevTool)

        set -uo pipefail

        header "Compare Two Files"
        left="${1:-}" right="${2:-}"
        [[ -n "$left" && -n "$right" ]] || usage "Give two files to compare." "Example: file-diff.sh old.txt new.txt"
        left="${left/#\~/$HOME}" right="${right/#\~/$HOME}"
        [[ -f "$left" ]] || fail "Not a file: ${left/#$HOME/~}"
        [[ -f "$right" ]] || fail "Not a file: ${right/#$HOME/~}"
        need_dev_tool git
        note "${left/#$HOME/~}  →  ${right/#$HOME/~}"

        # `git diff --no-index` works outside a repository and exits 1 when the files differ.
        stat=$(git diff --no-index --numstat -- "$left" "$right" 2>/dev/null)
        diff_status=$?
        (( diff_status <= 1 )) || fail "git couldn't compare these files."
        if (( diff_status == 0 )); then
          print
          ok "The files are identical."
          print
          exit 0
        fi

        added=${${(ps:\t:)stat}[1]} removed=${${(ps:\t:)stat}[2]}
        if [[ $added == - ]]; then print; warn "These look like binary files, so there is no line diff."; print; exit 0; fi
        print
        git diff --no-index --color=always --no-ext-diff -- "$left" "$right" | tail -n +5 | sed 's/^/   /'
        print
        footer "+${added} added · -${removed} removed"
        """#),

        ToolboxSource("find-duplicates.py", #"""
        #!/usr/bin/env python3
        # @name: Find Duplicate Files
        # @description: Files with exactly the same contents in a folder, biggest waste first, compared by checksum so matching names mean nothing. Nothing is deleted
        # @arg folder: folder -- The folder to search, and everything in it
        # @arg smallest?: number = 1 -- Ignore files under this many KB

        from __future__ import annotations

        import hashlib

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonArgs)

        SKIP = {".git", "node_modules", ".build", "DerivedData", ".Trash", "__pycache__", ".venv"}


        def human(size: float) -> str:
            for unit in ("B", "KB", "MB", "GB", "TB"):
                if size < 1000 or unit == "TB":
                    return f"{size:.0f} {unit}" if unit == "B" or size >= 100 else f"{size:.1f} {unit}"
                size /= 1000
            return ""


        def digest(path: str, limit: int = 0) -> str:
            hasher = hashlib.sha256()
            with open(path, "rb") as handle:
                if limit:
                    hasher.update(handle.read(limit))
                else:
                    for chunk in iter(lambda: handle.read(1 << 20), b""):
                        hasher.update(chunk)
            return hasher.hexdigest()


        def grouped(paths: list, key) -> list:
            groups = {}
            for path in paths:
                try:
                    groups.setdefault(key(path), []).append(path)
                except OSError:
                    continue
            return [group for group in groups.values() if len(group) > 1]


        folder = os.path.expanduser(arg(1))
        if not arg(1):
            usage("Pick a folder.", "Choose one, or pass its path.")
        if not os.path.isdir(folder):
            fail(f"Not a folder: {tilde(folder)}")
        smallest_text = arg(2, "1")
        if not smallest_text.isdigit():
            usage("The smallest size must be a whole number of KB.")
        smallest = int(smallest_text) * 1024

        by_size = {}
        scanned = 0
        for root, dirs, files in os.walk(folder):
            dirs[:] = [d for d in dirs if d not in SKIP]
            for name in files:
                path = os.path.join(root, name)
                if os.path.islink(path):
                    continue
                try:
                    size = os.path.getsize(path)
                except OSError:
                    continue
                scanned += 1
                if size >= max(smallest, 1):
                    by_size.setdefault(size, []).append(path)

        sets = []
        for size, paths in by_size.items():
            if len(paths) < 2:
                continue
            for rough in grouped(paths, lambda path: digest(path, 65536)):
                for exact in grouped(rough, digest):
                    sets.append((size, sorted(exact)))
        sets.sort(key=lambda entry: entry[0] * (len(entry[1]) - 1), reverse=True)

        header("Find Duplicate Files")
        kv("Folder", tilde(folder))
        kv("Scanned", f"{scanned:,} files")
        if not sets:
            print()
            ok("No duplicates")
            footer("Compared by contents; .git, node_modules and build folders are skipped")
            sys.exit(0)

        waste = sum(size * (len(paths) - 1) for size, paths in sets)
        for size, paths in sets[:15]:
            section(f"{human(size)} × {len(paths)}  {DIM}{human(size * (len(paths) - 1))} wasted{RESET}")
            for path in paths[:6]:
                item(os.path.relpath(path, folder))
            if len(paths) > 6:
                note(f"   and {len(paths) - 6} more")
        if len(sets) > 15:
            print()
            note(f"And {len(sets) - 15} smaller sets")
        print()
        warn(f"{len(sets)} set{'s' if len(sets) != 1 else ''} of duplicates, {human(waste)} could be freed")
        footer("Nothing was deleted. Keep one of each and move the rest to the Trash in Finder")
        """#),

        ToolboxSource("recent-changes.sh", #"""
        #!/bin/zsh
        # @name: Recently Changed Files
        # @description: Files changed in a folder in the last while, newest first, to see what a build, an installer or a tool just touched
        # @arg folder: folder -- Where to look
        # @arg within?: text = 60m -- How far back: 30m, 2h, 90s or plain minutes

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.uiFormat)

        header "Recently Changed Files"
        folder=${1:-}
        [[ -n $folder ]] || usage "Pick a folder." "Choose one, or pass its path."
        folder=${folder/#\~/$HOME}
        [[ -d $folder ]] || fail "Not a folder: ${folder/#$HOME/~}"
        folder=${folder:A}
        within=${2:-60m}
        [[ $within != *:* ]] || usage "Give a length of time, not a clock time." "Use 30m, 2h, 90s or minutes."
        parse_minutes $within; seconds=$REPLY
        minutes=$(( (seconds + 59) / 60 ))

        found=(${(f)"$(find "$folder" \( -name .git -o -name node_modules -o -name .build -o -name DerivedData -o -name .Trash \
          -o -path "$HOME/Library/Caches" \) -prune -o -type f -mmin -$minutes -exec stat -f '%m%t%z%t%N' {} + 2>/dev/null | sort -rn)"})
        duration $seconds
        kv Folder "${folder/#$HOME/~}"
        kv Within "the last $REPLY"
        if (( ! $#found )); then
          print; ok "Nothing changed"
          footer "Only files count; .git, node_modules, build folders and caches are skipped"
          exit 0
        fi

        section "Newest first"
        total=0
        for entry in $found; do
          fields=("${(@ps:\t:)entry}")
          total=$(( total + fields[2] ))
        done
        for entry in $found[1,40]; do
          fields=("${(@ps:\t:)entry}")
          ago $(( EPOCHSECONDS - fields[1] )); when=$REPLY
          human_bytes $fields[2]; size=$REPLY
          pad "$when" 12; when=$REPLY
          pad "$size" 9
          item "$DIM$when $REPLY$RESET ${fields[3]#$folder/}"
        done
        (( $#found > 40 )) && note "   and $(( $#found - 40 )) more"
        print
        plural $#found file; changed=$REPLY; human_bytes $total
        ok "$changed changed, $REPLY in all"
        footer "Only files count; .git, node_modules, build folders and caches are skipped"
        """#),

        ToolboxSource("folder-tree.py", #"""
        #!/usr/bin/env python3
        # @name: Folder Tree
        # @description: A folder's layout as a tree, with build output and dependencies folded away, ready to paste into a README, an issue or an AI prompt
        # @arg folder: folder -- The folder to draw
        # @arg depth?: number = 3 -- How many levels deep
        # @arg copy?: no|yes = no -- Also copy the plain tree to the clipboard

        from __future__ import annotations

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonClipboard)

        \#(ToolboxSnippets.pythonArgs)

        FOLDED = {".git", "node_modules", ".build", "DerivedData", "__pycache__", ".venv", "venv", "Pods", ".swiftpm",
                  ".next", ".gradle", ".idea", "dist", "build", "target", ".mypy_cache", ".pytest_cache"}
        HIDDEN = {".DS_Store"}
        PER_FOLDER = 30


        def draw(folder: str, prefix: str, depth: int, plain: list, shown: list, counts: dict) -> None:
            try:
                names = [n for n in os.listdir(folder) if n not in HIDDEN]
            except OSError:
                return
            folders = sorted((n for n in names if os.path.isdir(os.path.join(folder, n))), key=str.lower)
            files = sorted((n for n in names if not os.path.isdir(os.path.join(folder, n))), key=str.lower)
            ordered = folders + files
            for index, name in enumerate(ordered[:PER_FOLDER]):
                last = index == len(ordered[:PER_FOLDER]) - 1 and len(ordered) <= PER_FOLDER
                branch, indent = ("└── ", "    ") if last else ("├── ", "│   ")
                path = os.path.join(folder, name)
                if name in folders:
                    counts["folders"] += 1
                    folded = name in FOLDED
                    plain.append(f"{prefix}{branch}{name}/" + (" …" if folded else ""))
                    shown.append(f"{TRACK}{prefix}{branch}{RESET}{CYAN}{name}/{RESET}" + (f" {DIM}… folded{RESET}" if folded else ""))
                    if not folded:
                        if depth > 1:
                            draw(path, prefix + indent, depth - 1, plain, shown, counts)
                        elif os.listdir(path):
                            counts["deeper"] = True
                else:
                    counts["files"] += 1
                    plain.append(f"{prefix}{branch}{name}")
                    shown.append(f"{TRACK}{prefix}{branch}{RESET}{name}")
            if len(ordered) > PER_FOLDER:
                more = f"└── … {len(ordered) - PER_FOLDER} more"
                plain.append(prefix + more)
                shown.append(f"{TRACK}{prefix}{RESET}{DIM}{more}{RESET}")


        folder = os.path.expanduser(arg(1))
        if not arg(1):
            usage("Pick a folder.", "Choose one, or pass its path.")
        if not os.path.isdir(folder):
            fail(f"Not a folder: {tilde(folder)}")
        depth_text, copy_text = arg(2, "3"), arg(3, "no")
        if not depth_text.isdigit() or not 1 <= int(depth_text) <= 10:
            usage("The depth must be from 1 to 10.")
        if copy_text not in ("no", "yes"):
            usage(f"Unknown copy choice '{copy_text}'.", "Use no or yes.")

        root = os.path.basename(os.path.abspath(folder)) + "/"
        plain, shown, counts = [root], [f"{BOLD}{root}{RESET}"], {"folders": 0, "files": 0, "deeper": False}
        draw(folder, "", int(depth_text), plain, shown, counts)

        header("Folder Tree")
        print()
        for line in shown:
            print(f"   {line}")
        print()
        kv("Contains", f"{counts['folders']} folders, {counts['files']} files shown" + (", deeper levels not shown" if counts["deeper"] else ""))
        if copy_text == "yes":
            copy("\n".join(plain) + "\n")
            ok("Copied the plain tree")
        footer("Folded: dependencies, caches and build output. Run with copy set to yes to paste it somewhere")
        """#),

        ToolboxSource("archive-peek.py", #"""
        #!/usr/bin/env python3
        # @name: Peek Inside Archive
        # @description: What's in a zip, ipa, jar, whl or tar archive without unpacking it: size, biggest files, layout, an app's bundle id, and paths that would escape the folder (it exits 1 if any do)
        # @arg archive: file -- The archive to look inside (it is never changed or unpacked)

        from __future__ import annotations

        import plistlib
        import posixpath
        import tarfile
        import zipfile

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonArgs)


        def human(size: float) -> str:
            for unit in ("B", "KB", "MB", "GB", "TB"):
                if size < 1000 or unit == "TB":
                    return f"{size:.0f} {unit}" if unit == "B" or size >= 100 else f"{size:.1f} {unit}"
                size /= 1000
            return ""


        def escapes(name: str, link: str = "") -> bool:
            if name.startswith("/") or ".." in name.split("/"):
                return True
            if link:
                target = posixpath.normpath(posixpath.join(posixpath.dirname(name), link))
                return link.startswith("/") or target.startswith("..")
            return False


        path = os.path.expanduser(arg(1))
        if not arg(1):
            usage("Pick an archive.", "Choose one, or pass its path.")
        if not os.path.isfile(path):
            fail(f"Not a file: {tilde(path)}")

        entries = []  # (name, size, is_dir, unsafe)
        app_info = None
        if zipfile.is_zipfile(path):
            kind = "zip"
            with zipfile.ZipFile(path) as archive:
                for info in archive.infolist():
                    entries.append((info.filename, info.file_size, info.is_dir(), escapes(info.filename)))
                plists = [n for n in archive.namelist() if n.startswith("Payload/") and n.count("/") == 2 and n.endswith(".app/Info.plist")]
                if plists:
                    try:
                        app_info = plistlib.loads(archive.read(plists[0]))
                    except Exception:
                        app_info = {}
        elif tarfile.is_tarfile(path):
            kind = "tar"
            with tarfile.open(path) as archive:
                for member in archive.getmembers():
                    link = member.linkname if member.issym() or member.islnk() else ""
                    entries.append((member.name, member.size, member.isdir(), escapes(member.name, link)))
        else:
            fail("Not a zip or tar archive.", "This reads zip, ipa, jar, apk, whl, tar, tgz, tar.gz, tar.bz2 and tar.xz.")

        files = [entry for entry in entries if not entry[2]]
        unpacked = sum(entry[1] for entry in files)
        packed = os.path.getsize(path)

        header("Peek Inside Archive")
        kv("Archive", tilde(path))
        kv("Contains", f"{len(files):,} files, {len(entries) - len(files):,} folders")
        ratio = f"  {DIM}packed to {packed * 100 // unpacked}%{RESET}" if unpacked else ""
        kv("Size", f"{human(unpacked)} unpacked, {human(packed)} as {kind}{ratio}")

        if app_info is not None:
            section("App")
            for label, key in (("Name", "CFBundleName"), ("Bundle id", "CFBundleIdentifier"),
                               ("Version", "CFBundleShortVersionString"), ("Build", "CFBundleVersion"), ("Needs iOS", "MinimumOSVersion")):
                if app_info.get(key):
                    kv(label, app_info[key])

        section("Top level")
        top = {}
        for name, size, is_dir, _ in entries:
            first = name.strip("/").split("/")[0]
            if not first:
                continue
            count, total = top.get(first, (0, 0))
            top[first] = (count + (0 if is_dir else 1), total + size)
        for name, (count, total) in sorted(top.items(), key=lambda pair: -pair[1][1])[:12]:
            item(f"{clip(name, 40):<40} {DIM}{human(total):>9}  {count} file{'s' if count != 1 else ''}{RESET}")
        if len(top) > 12:
            note(f"   and {len(top) - 12} more")

        section("Largest files")
        for name, size, _, _ in sorted(files, key=lambda entry: -entry[1])[:10]:
            item(f"{DIM}{human(size):>9}{RESET}  {clip(name, 70)}")

        unsafe = [entry[0] for entry in entries if entry[3]]
        print()
        if unsafe:
            for name in unsafe[:10]:
                bad(f"Escapes the folder: {name}")
            warn(f"{len(unsafe)} path{'s' if len(unsafe) != 1 else ''} would land outside the folder it is unpacked into. Don't unpack it blindly")
            footer("Nothing was unpacked")
            sys.exit(1)
        ok("Every path stays inside the folder it is unpacked into")
        footer("Nothing was unpacked")
        """#),

        // MARK: - Converting

        ToolboxSource("resize-images.sh", #"""
        #!/bin/zsh
        # @name: Resize Images
        # @description: Shrinks images so neither side exceeds a size; copies go in a "resized" folder, originals untouched
        # @arg images: file -- An image, or type a folder's path to resize every image in it
        # @arg max?: number = 1600 -- The longest side, in pixels

        \#(ToolboxSnippets.ui)

        set -uo pipefail
        setopt nocaseglob

        header "Resize Images"
        target="${1:-}"
        max="${2:-1600}"
        if [[ ! -e "$target" || "$max" != <16-20000> ]]; then
          usage "Which images? Pass an image or a folder, and optionally the longest side in pixels (16-20000)." "e.g. ~/Desktop/photos 1200"
        fi

        if [[ -d "$target" ]]; then
          images=("$target"/*.(jpg|jpeg|png|heic|tif|tiff|gif|bmp)(N))
          output="$target/resized"
        else
          images=("$target")
          output="${target:h}/resized"
        fi
        (( ${#images} )) || fail "No images found in ${target/#$HOME/~}."
        mkdir -p "$output"

        kv From "${target/#$HOME/~}"
        kv "Max side" "$max px"
        print
        resized=0 copied=0 skipped=0 failed=0
        for image in $images; do
          clip "${image:t}" 34; pad "$REPLY" 34; name=$REPLY
          if [[ -e "$output/${image:t}" ]]; then
            item "$name ${DIM}already in the output folder, left as it is$RESET"; (( skipped++ )); continue
          fi
          size=($(sips -g pixelWidth -g pixelHeight "$image" 2>/dev/null | awk '/pixel/ { print $2 }'))
          if (( ${#size} != 2 )) || [[ "${size[1]}" != <-> || "${size[2]}" != <-> ]]; then
            bad "$name ${DIM}not an image sips can read$RESET"; (( failed++ ))
          elif (( size[1] <= max && size[2] <= max )); then
            cp "$image" "$output/"
            item "$name ${DIM}${size[1]}×${size[2]}, already small enough, copied as is$RESET"; (( copied++ ))
          elif sips -Z "$max" "$image" --out "$output/${image:t}" >/dev/null 2>&1; then
            new=($(sips -g pixelWidth -g pixelHeight "$output/${image:t}" | awk '/pixel/ { print $2 }'))
            ok "$name ${DIM}${size[1]}×${size[2]} → ${new[1]:-?}×${new[2]:-?}$RESET"; (( resized++ ))
          else
            bad "$name ${DIM}couldn't resize$RESET"; (( failed++ ))
          fi
        done
        print
        footer "$resized resized · $copied copied as is · $skipped already done · $failed failed · saved in ${output/#$HOME/~}"
        exit $(( failed > 0 ))
        """#),

        ToolboxSource("convert-images.sh", #"""
        #!/bin/zsh
        # @name: Convert Images
        # @description: Converts images to PNG, JPEG, HEIC or TIFF; copies go in a "converted" folder
        # @arg images: file -- An image, or type a folder's path to convert every image in it
        # @arg format: png|jpeg|heic|tiff -- The format to convert to

        \#(ToolboxSnippets.ui)

        set -uo pipefail
        setopt nocaseglob

        header "Convert Images"
        target="${1:-}"
        format="${2:-}"
        case "$format" in
          png|heic|tiff) extension=$format ;;
          jpeg|jpg) format=jpeg; extension=jpg ;;
          *) usage "Which images, and to what? Pass an image or a folder, then png, jpeg, heic or tiff." "e.g. ~/Desktop/photos jpeg" ;;
        esac
        [[ -e "$target" ]] || usage "Not found: ${target/#$HOME/~}"

        if [[ -d "$target" ]]; then
          images=("$target"/*.(jpg|jpeg|png|heic|tif|tiff|gif|bmp|webp)(N))
          output="$target/converted"
        else
          images=("$target")
          output="${target:h}/converted"
        fi
        (( ${#images} )) || fail "No images found in ${target/#$HOME/~}."
        mkdir -p "$output"

        kv From "${target/#$HOME/~}"
        kv To "${(U)format}"
        print
        converted=0
        for image in $images; do
          destination="$output/${${image:t}:r}.$extension"
          clip "${image:t}" 34; pad "$REPLY" 34
          if [[ -e "$destination" ]]; then
            item "$REPLY ${DIM}${destination:t} already exists, left as it is$RESET"; (( converted++ )); continue
          fi
          if sips -s format "$format" "$image" --out "$destination" >/dev/null 2>&1; then
            ok "$REPLY ${DIM}→ ${destination:t}$RESET"
            (( converted++ ))
          else
            bad "$REPLY ${DIM}couldn't convert$RESET"
          fi
        done
        print
        footer "Converted $converted of ${#images} · saved in ${output/#$HOME/~}"
        exit $(( converted < ${#images} ))
        """#),

        ToolboxSource("bulk-rename.py", #"""
        #!/usr/bin/env python3
        # @name: Bulk Rename
        # @description: Renames the files in a folder with a regex; shows a preview first and never overwrites. {n} in the replacement is a running number
        # @arg folder: folder -- The folder whose files to rename
        # @arg pattern: text -- A regex to find in the names, like IMG_(\d+)
        # @arg replacement?: text -- What to put instead; {n} is a running number (empty removes the match)
        # @arg apply?: flag -- Rename for real; without it you only see a preview

        import re

        \#(ToolboxSnippets.pythonUI)

        header("Bulk Rename")
        arguments = [argument for argument in sys.argv[1:] if argument != "--apply"]
        should_apply = "--apply" in sys.argv[1:]
        # An empty replacement is left off the end, so two arguments mean "replace with nothing".
        if len(arguments) not in (2, 3) or not os.path.isdir(os.path.expanduser(arguments[0])):
            usage("Pass a folder, a regex and a replacement, quoting the last two.", 'e.g. ~/Photos "IMG_(\\d+)" "Trip-{n}"  then --apply to rename')

        folder, pattern = os.path.expanduser(arguments[0]), arguments[1]
        replacement = arguments[2] if len(arguments) == 3 else ""
        try:
            regex = re.compile(pattern)
        except re.error as error:
            usage(f"That regex doesn't work: {error}")

        names = sorted(name for name in os.listdir(folder) if not name.startswith(".") and os.path.isfile(os.path.join(folder, name)))
        matching = [name for name in names if regex.search(name)]
        width = len(str(len(matching)))
        renames = []
        for number, name in enumerate(matching, 1):
            try:
                new = regex.sub(replacement.replace("{n}", str(number).zfill(width)), name)
            except (re.error, IndexError) as error:
                usage(f"That replacement doesn't work: {error}")
            if new != name:
                renames.append((name, new))

        if not renames:
            fail(f"Nothing to rename: none of the {len(names)} file names match.", "Check the regex; it's matched against each name, not the whole path.")

        existing = {name.lower() for name in os.listdir(folder)}
        targets = [new.lower() for _, new in renames]
        problems = []
        for old, new in renames:
            if not new or "/" in new:
                problems.append(f"{old}: the new name '{new}' isn't usable")
            elif targets.count(new.lower()) > 1:
                problems.append(f"{old}: more than one file would become '{new}'")
            elif new.lower() in existing and new.lower() != old.lower():
                problems.append(f"{old}: '{new}' already exists")

        kv("Folder", tilde(folder))
        kv("Changing", f"{len(renames)} of {len(names)} files")
        print()
        for old, new in renames:
            line = f"{clip(old, 34):<34} {DIM}\u2192{RESET} {new}"
            if should_apply and not problems:
                os.rename(os.path.join(folder, old), os.path.join(folder, new))
                ok(line)
            else:
                item(line)
        if problems:
            section("Fix these first")
            for problem in problems:
                bad(problem)
            print()
            footer("Nothing was renamed")
            sys.exit(1)
        print()
        footer(f"Renamed {len(renames)} files" if should_apply else f"Preview only · add --apply to rename these {len(renames)} files")
        """#),
    ]
}
