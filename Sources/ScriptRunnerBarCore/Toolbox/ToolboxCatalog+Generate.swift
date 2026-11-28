extension ToolboxCatalog {
    /// Things to make: identifiers, secrets and checksums. Results go to the clipboard.
    static let generate: [ToolboxScript] = [
        ToolboxScript(.text, "uuid.sh", #"""
        #!/bin/zsh
        # @name: Generate UUID
        # @description: Fresh lowercase UUIDs, copied to the clipboard
        # @args: [count]

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Generate UUID"
        count="${1:-1}"
        [[ "$count" == <1-1000> ]] || usage "The count must be a number from 1 to 1000."

        uuids=$(for _ in {1..$count}; do uuidgen | tr '[:upper:]' '[:lower:]'; done)
        print -rn -- "$uuids" | pbcopy
        block "$uuids"
        print
        footer "$count UUID$( (( count == 1 )) || print -n s) · copied to the clipboard"
        """#),
        ToolboxScript(.text, "password.sh", #"""
        #!/bin/zsh
        # @name: Password
        # @description: Generate a strong password and copy it to the clipboard, marked private so clipboard managers skip it. Args: a length (default 24), or "words" for a memorable passphrase, optionally with a word count (words 6).
        # @args: [length] or words [count]  (default: 24 characters)

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.copySecret)
        \#(ToolboxSnippets.uiFormat)

        # No look-alikes (l 1 I O 0), so it can be read aloud or typed from a screen.
        readonly LOWER=abcdefghijkmnopqrstuvwxyz UPPER=ABCDEFGHJKLMNPQRSTUVWXYZ
        readonly DIGITS=23456789 SYMBOLS='!@#$%^&*-_=+?'
        readonly DICT=/usr/share/dict/words

        # $1 uniform picks from 1..$2 in reply, from /dev/urandom. Values past the
        # last whole multiple of $2 are thrown away, so there is no modulo bias.
        random_picks() {
          local count=$1 max=$2 v
          local limit=$(( 4294967296 - 4294967296 % max ))
          reply=()
          while (( $#reply < count )); do
            for v in $(od -An -v -tu4 -N$(( 4 * count )) /dev/urandom); do
              (( v < limit )) && reply+=($(( v % max + 1 )))
              (( $#reply == count )) && break
            done
          done
        }

        # True when $1 contains any character of $2. Quoted on purpose: the symbol
        # set would mean negation and ranges inside a [...] pattern.
        has_any() {
          local c
          for c in ${(s::)2}; do [[ $1 == *"$c"* ]] && return 0; done
          return 1
        }

        # Draw until every character class is present: sites love demanding that.
        make_password() {
          local length=$1 chars=$LOWER$UPPER$DIGITS$SYMBOLS pick set
          while true; do
            random_picks $length ${#chars}
            REPLY=''
            for pick in $reply; do REPLY+=${chars[pick]}; done
            for set in $LOWER $UPPER $DIGITS $SYMBOLS; do has_any "$REPLY" "$set" || continue 2; done
            break
          done
          bits=$(( length * log2(${#chars}) ))
        }

        make_passphrase() {
          local count=$1 pick
          [[ -r $DICT ]] || fail "No word list at $DICT."
          local -a words=(${(f)"$(grep -E '^[a-z]{4,7}$' $DICT)"}) chosen=()
          random_picks $count $#words
          for pick in $reply; do chosen+=(${(C)words[pick]}); done
          random_picks 1 10
          REPLY="${(j:-:)chosen}-$(( reply[1] - 1 ))"
          bits=$(( count * log2($#words) + log2(10) ))
        }

        # Average time to guess it at a trillion guesses a second.
        crack_time() {
          local seconds=$(( 2.0 ** (bits - 1) / 1e12 )) years
          years=$(( seconds / 31557600 ))
          if   (( seconds < 1 ));       then REPLY='under a second'
          elif (( years < 1 ));         then duration $seconds
          elif (( years < 1e3 ));       then printf -v REPLY '%.0f years' $years
          elif (( years < 1e6 ));       then printf -v REPLY '%.0f thousand years' $(( years / 1e3 ))
          elif (( years < 1e9 ));       then printf -v REPLY '%.0f million years' $(( years / 1e6 ))
          elif (( years < 1.38e10 ));   then printf -v REPLY '%.1f billion years' $(( years / 1e9 ))
          else REPLY='longer than the universe has existed'
          fi
        }

        bits=0
        choice=${1:-24}
        case $choice in
          words)
            count=${2:-5}
            [[ $count == <3-12> ]] || fail "Word count must be 3 to 12."
            make_passphrase $count ;;
          <8-128>) make_password $choice ;;
          *) fail "Not a length: $choice" "Use 8 to 128, or: words [count]." ;;
        esac
        secret=$REPLY

        copy_secret "$secret"

        header "Password"
        print
        gradient_text "$secret" "$GRAD_COOL"
        print -r -- "   $REPLY"
        print

        grade up $bits 50 70 100; level=$REPLY
        bar $(( bits / 128.0 )) 24 "$GRAD_COOL"; gauge=$REPLY
        badge $level
        row "${LEVEL_COLORS[level + 1]}" ▲ Strength "" "$(( int(bits) )) bits" "$gauge  $REPLY"
        print
        note "●  Copied to the clipboard · ${#secret} characters"
        crack_time
        note "   Guessing it at a trillion tries a second: $REPLY"
        print
        """#),
        ToolboxScript(.text, "hash.sh", #"""
        #!/bin/zsh
        # @name: Hash File or Text
        # @description: MD5, SHA-1 and SHA-256 of a file, some text, or the clipboard
        # @args: [file or text]

        \#(ToolboxSnippets.ui)

        set -uo pipefail

        header "Hash File or Text"
        if (( $# == 1 )) && [[ -f "$1" ]]; then
          target="$1"
          label="${1/#$HOME/~}"
        else
          target=$(mktemp)
          trap 'rm -f "$target"' EXIT
          if (( $# > 0 )); then print -rn -- "$*" > "$target"; label="the text given"; else pbpaste > "$target"; label="the clipboard"; fi
        fi

        kv Input "$label"
        kv Size "$(wc -c < "$target" | tr -d ' ') bytes"
        print
        kv MD5 "$(md5 -q "$target")"
        kv SHA-1 "$(shasum -a 1 "$target" | cut -d' ' -f1)"
        kv SHA-256 "$BOLD$(shasum -a 256 "$target" | cut -d' ' -f1)$RESET"
        print
        footer "Compare SHA-256 with the one a download page publishes to verify the file"
        """#),
    ]
}
