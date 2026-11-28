extension ToolboxCatalog {
    /// Batch jobs on files and images.
    static let files: [ToolboxScript] = [
        ToolboxScript(.files, "resize-images.sh", #"""
        #!/bin/zsh
        # @name: Resize Images
        # @description: Shrinks images so neither side exceeds a size; copies go in a "resized" folder, originals untouched
        # @args: <image or folder> [max pixels]  (default: 1600)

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

        ToolboxScript(.files, "convert-images.sh", #"""
        #!/bin/zsh
        # @name: Convert Images
        # @description: Converts images to PNG, JPEG, HEIC or TIFF; copies go in a "converted" folder
        # @args: <image or folder> <png|jpeg|heic|tiff>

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

        ToolboxScript(.files, "bulk-rename.py", #"""
        #!/usr/bin/env python3
        # @name: Bulk Rename
        # @description: Renames the files in a folder with a regex; shows a preview first and never overwrites. {n} in the replacement is a running number
        # @args: <folder> "<regex>" "<replacement>" [--apply]  e.g. ~/Photos "IMG_(\d+)" "Trip-{n}"

        import re

        \#(ToolboxSnippets.pythonUI)

        header("Bulk Rename")
        arguments = [argument for argument in sys.argv[1:] if argument != "--apply"]
        should_apply = "--apply" in sys.argv[1:]
        if len(arguments) != 3 or not os.path.isdir(os.path.expanduser(arguments[0])):
            usage("Pass a folder, a regex and a replacement, quoting the last two.", 'e.g. ~/Photos "IMG_(\\d+)" "Trip-{n}"  then --apply to rename')

        folder, pattern, replacement = os.path.expanduser(arguments[0]), arguments[1], arguments[2]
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
