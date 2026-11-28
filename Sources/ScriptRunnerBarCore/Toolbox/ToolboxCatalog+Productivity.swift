extension ToolboxCatalog {
    /// Small helpers for the working day: clipboard, paths and sharing.
    static let productivity: [ToolboxScript] = [
        ToolboxScript(.productivity, "qr-code.sh", #"""
        #!/bin/zsh
        # @name: QR Code
        # @description: Turn a link or any text into a QR code to scan with your phone. With no text it uses the clipboard. Start with "save" to also put a PNG on the Desktop. Examples: https://example.com · save Meeting room 4
        # @args: [save] [text]  (default: the clipboard; save also writes a PNG to the Desktop)

        \#(ToolboxSnippets.ui)

        readonly MAX_CHARS=1500   # beyond this the code gets too dense to scan
        readonly QUIET=2          # extra white border, in modules, around the code

        save=0
        [[ ${1-} == save ]] && { save=1; shift }
        text=${(j: :)@}
        [[ -n $text ]] || text=$(pbpaste)
        [[ -n $text ]] || fail "Nothing to encode." "Copy some text first, or pass it as an argument."
        (( ${#text} <= MAX_CHARS )) || fail "Too long to scan reliably: ${#text} characters." "Keep it under $MAX_CHARS."

        png=''
        if (( save )); then
          strftime -s png '%Y-%m-%d at %H.%M.%S' $EPOCHSECONDS
          png="$HOME/Desktop/QR Code $png.png"
        fi

        # CoreImage draws the code; one line of 0/1 per module row comes back.
        # JavaScript for Automation ships with macOS, so nothing to install.
        # (Not named "modules": that is a read-only zsh variable.)
        matrix=$(osascript -l JavaScript - "$text" "$png" <<'JS' 2>&1
        ObjC.import('CoreImage'); ObjC.import('AppKit')
        function run(argv) {
          const filter = $.CIFilter.filterWithName('CIQRCodeGenerator')
          filter.setValueForKey($(argv[0]).dataUsingEncoding($.NSUTF8StringEncoding), 'inputMessage')
          filter.setValueForKey($('M'), 'inputCorrectionLevel')
          const image = filter.outputImage
          if (argv[1]) {
            const big = $.NSBitmapImageRep.alloc.initWithCIImage(image.imageByApplyingTransform($.CGAffineTransformMakeScale(16, 16)))
            big.representationUsingTypeProperties($.NSBitmapImageFileTypePNG, $()).writeToFileAtomically(argv[1], true)
          }
          const rep = $.NSBitmapImageRep.alloc.initWithCIImage(image)
          const rows = []
          for (let y = 0; y < rep.pixelsHigh; y++) {
            let row = ''
            for (let x = 0; x < rep.pixelsWide; x++) row += rep.colorAtXY(x, y).redComponent < 0.5 ? '1' : '0'
            rows.push(row)
          }
          return rows.join('\n')
        }
        JS
        ) || fail "macOS could not draw the code." "$matrix"

        # Pad with white modules, then draw two module rows per text line with half
        # blocks, black on white so phones read it on dark terminals too. Without
        # colour, a dark terminal is assumed and the blocks are drawn light.
        rows=("${(@f)matrix}")
        width=$(( ${#rows[1]} + 2 * QUIET ))
        blank=${(l:width::0:)${:-}}
        padded=()
        for (( i = 0; i < QUIET; i++ )); do padded+=($blank); done
        for row in $rows; do padded+=("${(l:QUIET::0:)${:-}}$row${(l:QUIET::0:)${:-}}"); done
        for (( i = 0; i < QUIET; i++ )); do padded+=($blank); done
        (( $#padded % 2 )) && padded+=($blank)

        if [[ -n $RESET ]]; then
          ink=$'\e[38;2;0;0;0m\e[48;2;255;255;255m'
          typeset -A glyph=(11 █ 10 ▀ 01 ▄ 00 ' ')
        else
          ink=''
          typeset -A glyph=(00 █ 01 ▀ 10 ▄ 11 ' ')
        fi

        header "QR Code"
        print
        for (( i = 1; i <= $#padded; i += 2 )); do
          top=$padded[i] bottom=$padded[i+1] line=''
          for (( x = 1; x <= width; x++ )); do line+=${glyph[$top[x]$bottom[x]]}; done
          print -r -- "   $ink$line$RESET"
        done
        print

        preview=${${text//[[:space:]]##/ }[1,60]}
        (( ${#text} > 60 )) && preview+="…"
        kv Encodes "$preview"
        kv Size "${#text} characters · ${#rows[1]}×${#rows[1]} modules"
        [[ -n $png ]] && [[ -f $png ]] && kv Saved "${png/#$HOME/~}"
        print
        footer "Point your phone camera at it · \"save\" also writes a PNG to the Desktop"
        """#),

        ToolboxScript(.productivity, "clipboard-clean.sh", ##"""
        #!/bin/zsh
        # @name: Clean Clipboard
        # @description: Tidy the clipboard and put it back as plain text. JSON gets pretty-printed, links lose tracking junk (utm_, fbclid, gclid...), text loses formatting, smart quotes, odd spaces and trailing blanks. Args: auto (default) | json | url | text.
        # @args: [auto | json | url | text]  (default: auto)

        \##(ToolboxSnippets.ui)
        setopt extendedglob

        # Query keys that only exist to track you, as lower-case patterns.
        readonly -a TRACKERS=(
          'utm_*' fbclid gclid dclid gbraid wbraid msclkid yclid twclid igshid
          'mc_[ce]id' '_hs*' mkt_tok si ref_src spm trk 'trk_*'
        )

        changes=()

        is_tracker() {
          local pattern
          for pattern in $TRACKERS; do [[ ${1:l} == ${~pattern} ]] && return 0; done
          return 1
        }

        # Pretty JSON in REPLY; fails when $1 is not JSON. jq when present (macOS 15+
        # or Homebrew), else JavaScript for Automation, which every Mac has.
        json_pretty() {
          if (( $+commands[jq] )); then
            REPLY=$(jq --indent 2 . <<< "$1" 2>/dev/null)
          else
            REPLY=$(osascript -l JavaScript -e 'function run(argv) { return JSON.stringify(JSON.parse(argv[0]), null, 2) }' "$1" 2>/dev/null)
          fi
        }

        clean_json() {
          json_pretty "$1" || fail "That is not valid JSON."
          changes+=("pretty-printed the JSON")
        }

        clean_url() {
          local url=${1//[[:space:]]/} fragment='' param
          local -a kept=() dropped=()
          if [[ $url == *'#'* ]]; then fragment="#${url#*\#}"; url=${url%%\#*}; fi
          if [[ $url == *'?'* ]]; then
            for param in ${(s:&:)${url#*\?}}; do
              if is_tracker ${param%%=*}; then dropped+=(${param%%=*}); else kept+=($param); fi
            done
            url="${url%%\?*}${kept:+?${(j:&:)kept}}"
          fi
          REPLY=$url$fragment
          (( $#dropped )) && changes+=("removed ${(j:, :)dropped}")
        }

        clean_text() {
          local text=$1 before
          before=$text
          text=${text//[$'\u00a0\u2007\u202f']/ }          # no-break spaces
          text=${text//[$'\u200b\u200c\u200d\ufeff']/}     # invisible characters
          text=${text//[‘’‚′]/\'}
          text=${text//[“”„″]/\"}
          text=${text//[–—]/-}
          text=${text//…/...}
          [[ $text != $before ]] && changes+=("straightened quotes, dashes and spaces")

          before=$text
          local -a lines=("${(@f)text}")
          lines=("${(@)lines%%[[:blank:]]##}")              # trailing blanks
          text=${(F)lines}
          text=${text//$'\n\n\n'##/$'\n\n'}                 # at most one empty line
          text=${${text##[[:space:]]##}%%[[:space:]]##}     # outer whitespace
          [[ $text != $before ]] && changes+=("trimmed blank space")
          REPLY=$text
        }

        detect() {
          if [[ $1 == [[:space:]]#[\{\[]* ]] && json_pretty "$1"; then REPLY=json
          elif [[ $1 =~ '^[[:space:]]*https?://[^[:space:]]+[[:space:]]*$' ]]; then REPLY=url
          else REPLY=text
          fi
        }

        # First $2 lines of $1, each cut to fit, dimmed.
        preview() {
          local -a lines=("${(@f)1}")
          local line
          for line in ${lines[1,$2]}; do
            (( ${#line} > 72 )) && line="${line[1,71]}…"
            print -r -- "     $DIM$line$RESET"
          done
          (( $#lines > $2 )) && print -r -- "     $DIM… $(( $#lines - $2 )) more lines$RESET"
        }

        original=$(pbpaste)
        [[ -n $original ]] || fail "The clipboard is empty, or holds no text."

        mode=${1:-auto}
        case $mode in
          auto) detect "$original"; mode=$REPLY ;;
          json|url|text) ;;
          *) fail "Unknown mode: $mode" "Use auto, json, url or text." ;;
        esac

        clean_$mode "$original"
        cleaned=$REPLY
        print -rn -- "$cleaned" | pbcopy || fail "Could not write the clipboard."

        header "Clean Clipboard"
        badge 3 ${(U)mode}
        print -r -- "   $REPLY  $DIM${#original} → ${#cleaned} characters$RESET"
        print
        if (( $#changes )); then
          for change in $changes; do ok "$change"; done
        else
          tip "Already tidy"
        fi
        ok "copied back as plain text"
        section "Now on the clipboard"
        preview "$cleaned" 8
        print
        """##),

        ToolboxScript(.productivity, "copy-finder-path.sh", #"""
        #!/bin/zsh
        # @name: Copy Finder Path
        # @description: Copies the path of whatever is selected in Finder, as a full path, ~ path, quoted for the shell, or just the name
        # @args: [full|home|quoted|name]  (default: full)

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Copy Finder Path"
        mode="${1:-full}"
        [[ "$mode" == (full|home|quoted|name) ]] || usage "How should it be copied? Pass full, home, quoted or name." "full is the default."

        # The first run asks permission to control Finder.
        selection=$(osascript <<'APPLESCRIPT' 2>/dev/null
        tell application "Finder"
          set theItems to selection as alias list
          set output to ""
          repeat with theItem in theItems
            set output to output & POSIX path of theItem & linefeed
          end repeat
          return output
        end tell
        APPLESCRIPT
        ) || fail "Couldn't ask Finder for its selection." "Allow ScriptRunnerBar to control Finder in System Settings > Privacy & Security > Automation."

        paths=(${(f)selection})
        (( ${#paths} )) || fail "Nothing is selected in Finder." "Select files or folders in a Finder window first."

        result=()
        for entry in $paths; do
          entry=${entry%/}
          case "$mode" in
            full) result+=("$entry") ;;
            home) result+=("${entry/#$HOME/~}") ;;
            quoted) result+=("${(qq)entry}") ;;
            name) result+=("${entry:t}") ;;
          esac
        done

        print -rl -- $result | pbcopy
        block "${(F)result}"
        print
        footer "${#result} path(s) as $mode · copied to the clipboard"
        """#),
    ]
}
