// swiftlint:disable file_length
// One file per category on purpose: it is script text, not logic, and keeping a category together is the point.

extension ToolboxCatalog {
    static let text: [ToolboxSource] = [
        // MARK: - Data formats

        ToolboxSource("format-json.py", #"""
        #!/usr/bin/env python3
        # @name: Format JSON
        # @description: Pretty-prints (or minifies) the JSON on the clipboard and copies it back
        # @arg minify?: flag -- One line instead of indented

        import json

        \#(ToolboxSnippets.pythonUI)
        \#(ToolboxSnippets.pythonClipboard)
        \#(ToolboxSnippets.pythonClipboardJSON)

        header("Format JSON")
        source, data = clipboard_json()

        minify = "--minify" in sys.argv[1:]
        if minify:
            result = json.dumps(data, separators=(",", ":"), ensure_ascii=False)
        else:
            result = json.dumps(data, indent=2, ensure_ascii=False)
        copy(result)
        block(result)
        print()
        footer(f"{'Minified' if minify else 'Formatted'} · {len(source)} → {len(result)} characters · {COPIED}")
        """#),

        ToolboxSource("json-query.py", #"""
        #!/usr/bin/env python3
        # @name: JSON Query
        # @description: Pulls values out of the JSON on the clipboard with a path like .items[0].name or .users[*].email; no path shows its structure
        # @arg path?: text -- Like .items[0].name, .users[*].email or .tags | length (empty shows the structure)

        import json
        import re

        \#(ToolboxSnippets.pythonUI)
        \#(ToolboxSnippets.pythonClipboard)
        \#(ToolboxSnippets.pythonClipboardJSON)

        TOKEN = re.compile(r"\.?([^.\[\]|\s]+)|\[(\*|-?\d+)?\]")
        MAX_OUTLINE_DEPTH = 3


        def kind(value) -> str:
            if isinstance(value, dict):
                return f"object ({len(value)} keys)"
            if isinstance(value, list):
                return f"array ({len(value)} items)"
            if isinstance(value, bool):
                return "boolean"
            if isinstance(value, (int, float)):
                return "number"
            return "null" if value is None else "string"


        def outline(value, indent: int = 0) -> None:
            pad = "  " * indent
            if isinstance(value, dict):
                children = list(value.items())[:40]
            elif isinstance(value, list) and value:
                children = [("[0]", value[0])]
            else:
                return
            for key, child in children:
                print(f"   {pad}{key}  {DIM}{kind(child)}{RESET}")
                if indent < MAX_OUTLINE_DEPTH:
                    outline(child, indent + 1)


        def query(data, path: str):
            results, fanned_out = [data], False
            for match in TOKEN.finditer(path):
                key, index = match.groups()
                step = []
                for value in results:
                    if key is not None:
                        if isinstance(value, dict) and key in value:
                            step.append(value[key])
                        elif isinstance(value, list) and key.lstrip("-").isdigit() and -len(value) <= int(key) < len(value):
                            step.append(value[int(key)])
                        else:
                            raise KeyError(f"no '{key}' in {kind(value)}")
                    elif not isinstance(value, list):
                        raise KeyError(f"[] needs an array, found {kind(value)}")
                    elif index in (None, "*"):
                        step.extend(value)
                        fanned_out = True
                    elif -len(value) <= int(index) < len(value):
                        step.append(value[int(index)])
                    else:
                        raise KeyError(f"index {index} is out of range (array has {len(value)} items)")
                results = step
            return results if fanned_out else results[0]


        header("JSON Query")
        source, data = clipboard_json()

        path, _, function = " ".join(sys.argv[1:]).partition("|")
        path, function = path.strip(), function.strip()
        if not path and not function:
            kv("Root", kind(data))
            print()
            outline(data)
            print()
            footer("Pass a path like .items[0].name to pull values out")
            sys.exit(0)

        try:
            result = query(data, path)
        except KeyError as error:
            fail(f"Not found: {error.args[0]}", "Run it without a path to see the structure.")
        if function == "length":
            result = len(result)
        elif function == "keys":
            if not isinstance(result, dict):
                fail("keys needs an object.", f"{path or 'The root'} is {kind(result)}.")
            result = list(result)
        elif function:
            usage(f"Unknown function '{function}'.", "Use length or keys, e.g. .tags | length")

        kv("Path", f"{path or '.'}{' | ' + function if function else ''}")
        kv("Result", kind(result))
        print()
        block(result if isinstance(result, str) else json.dumps(result, indent=2, ensure_ascii=False))
        print()
        # Shown only: copying would replace the JSON you're exploring.
        footer("Shown here only" if PIPED else "Shown here only, so the JSON stays on the clipboard for the next query")
        """#),

        ToolboxSource("decode-jwt.py", #"""
        #!/usr/bin/env python3
        # @name: Decode JWT
        # @description: A JWT's header and claims with readable dates; reads the clipboard if no token is given
        # @arg token?: text -- The token (default: the one on the clipboard)

        import base64
        import json
        from datetime import datetime, timezone

        \#(ToolboxSnippets.pythonUI)
        \#(ToolboxSnippets.pythonClipboard)

        DATE_CLAIMS = {"iat": "issued", "nbf": "not before", "exp": "expires"}


        def decode(segment: str) -> dict:
            return json.loads(base64.urlsafe_b64decode(segment + "=" * (-len(segment) % 4)))


        def describe(seconds: float) -> str:
            seconds = int(abs(seconds))
            days, rest = divmod(seconds, 86400)
            hours, rest = divmod(rest, 3600)
            parts = [f"{value}{unit}" for value, unit in ((days, "d"), (hours, "h"), (rest // 60, "m")) if value]
            return " ".join(parts) or "under a minute"


        header("Decode JWT")
        token = (sys.argv[1] if len(sys.argv) > 1 else paste()).strip()
        if token.lower().startswith("bearer "):
            token = token[7:].strip()
        parts = token.split(".")
        if len(parts) < 2:
            usage("That doesn't look like a JWT.", f"Expected header.payload.signature, as an argument or {INPUT_WHERE}.")
        try:
            head, payload = decode(parts[0]), decode(parts[1])
        except ValueError as error:
            fail("Couldn't decode the token.", str(error))

        section("Header")
        block(json.dumps(head, indent=2))
        section("Payload")
        block(json.dumps(payload, indent=2, ensure_ascii=False))

        dates = {key: payload[key] for key in DATE_CLAIMS if isinstance(payload.get(key), (int, float))}
        if dates:
            section("Dates")
            for key, value in dates.items():
                kv(DATE_CLAIMS[key], f"{datetime.fromtimestamp(value, timezone.utc).astimezone():%Y-%m-%d %H:%M:%S %Z}")
        print()
        if "exp" in dates:
            remaining = dates["exp"] - datetime.now(timezone.utc).timestamp()
            if remaining > 0:
                ok(f"Valid for another {describe(remaining)}.")
            else:
                bad(f"Expired {describe(remaining)} ago.")
            print()
        footer(f"Algorithm {head.get('alg', '?')} · decoded only: the signature was not verified")
        """#),

        ToolboxSource("encode-decode.py", #"""
        #!/usr/bin/env python3
        # @name: Encode / Decode
        # @description: Base64, Base64URL, URL, HTML entities and hex, for text or the clipboard; decode works out the format by itself; the result is copied
        # @arg action: encode|decode = encode -- What to do
        # @arg format?: base64|base64url|url|html|hex -- The format (default: base64 to encode; decoding works it out)
        # @arg text?: text -- The text (default: the clipboard)

        import base64
        import html
        import re
        from urllib.parse import quote, unquote

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonArgs)
        \#(ToolboxSnippets.pythonClipboard)

        LABELS = {"base64": "Base64", "base64url": "Base64URL", "url": "URL encoding", "html": "HTML entities", "hex": "Hex"}


        def from_base64(text: str, url_safe: bool) -> str:
            compact = re.sub(r"\s", "", text).rstrip("=")
            padded = compact + "=" * (-len(compact) % 4)
            return base64.b64decode(padded, altchars=b"-_" if url_safe else None, validate=True).decode("utf-8")


        ENCODERS = {
            "base64": lambda text: base64.b64encode(text.encode()).decode(),
            "base64url": lambda text: base64.urlsafe_b64encode(text.encode()).decode().rstrip("="),
            "url": lambda text: quote(text, safe=""),
            "html": html.escape,
            "hex": lambda text: text.encode().hex(),
        }
        DECODERS = {
            "base64": lambda text: from_base64(text, url_safe=False),
            "base64url": lambda text: from_base64(text, url_safe=True),
            "url": unquote,
            "html": html.unescape,
            "hex": lambda text: bytes.fromhex(re.sub(r"^0x|\s", "", text.strip())).decode("utf-8"),
        }


        def detect(text: str):
            """The likeliest format, most specific first; None when nothing fits."""
            text = text.strip()
            if re.fullmatch(r"eyJ[\w-]*\.[\w-]+\.[\w-]*", text):
                return "jwt"
            if re.search(r"%[0-9A-Fa-f]{2}", text):
                return "url"
            if re.search(r"&(#\d+|#x[0-9A-Fa-f]+|[A-Za-z]+);", text):
                return "html"
            if re.fullmatch(r"(0x)?([0-9A-Fa-f]{2})+", text):
                return "hex"
            if re.fullmatch(r"[A-Za-z0-9+/\s]+={0,2}", text):
                return "base64"
            if re.fullmatch(r"[A-Za-z0-9_-]+={0,2}", text):
                return "base64url"
            return None


        def readable(text: str) -> bool:
            return all(char.isprintable() or char in "\n\r\t" for char in text)


        header("Encode / Decode")
        arguments = words()
        if not arguments or arguments[0] not in ("encode", "decode"):
            usage("Encode or decode? Pass encode or decode, then optionally a format and the text.",
                  "Formats: base64, base64url, url, html, hex · with no text it uses the clipboard")
        mode, rest = arguments[0], arguments[1:]
        named = rest.pop(0) if rest and rest[0] in LABELS else None
        text = " ".join(rest) or paste()
        if not text.strip():
            fail(f"Nothing to {mode}: no text given, and {INPUT_NAME} is empty.")

        if mode == "encode":
            format_ = named or "base64"
            result = ENCODERS[format_](text)
        else:
            format_ = named or detect(text)
            if format_ == "jwt":
                fail("That's a JWT.", "Decode JWT shows its header and claims, with readable dates.")
            if format_ is None:
                fail("Couldn't tell what format that is.", "Name it, e.g. decode url <text>")
            try:
                result = DECODERS[format_](text)
            except ValueError:  # covers bad Base64, bad hex and bytes that aren't UTF-8
                result = None
            if result is None or not readable(result):
                fail(f"That isn't readable {LABELS[format_]}.", "It may be binary data, or another format: name one, e.g. decode hex <text>")

        copy(result)
        kv("Format", LABELS[format_] + (" (detected)" if mode == "decode" and not named else ""))
        kv("Length", f"{len(text)} → {len(result)} characters")
        print()
        block(result)
        print()
        footer(f"{mode.capitalize()}d · {COPIED}")
        """#),

        ToolboxSource("csv-markdown.py", #"""
        #!/usr/bin/env python3
        # @name: CSV to Markdown Table
        # @description: Turn a table copied from a spreadsheet, or a CSV file, into a Markdown table and put it on the clipboard
        # @arg delimiter?: auto|comma|tab|semicolon|pipe = auto -- What separates the columns
        # @arg file?: file -- A file to read instead of the clipboard (it is never changed)

        from __future__ import annotations

        import csv
        import io

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonClipboard)

        \#(ToolboxSnippets.pythonArgs)

        \#(ToolboxSnippets.pythonSource)

        DELIMITERS = {"comma": ",", "tab": "\t", "semicolon": ";", "pipe": "|"}

        choice = arg(1, "auto")
        if choice != "auto" and choice not in DELIMITERS:
            usage(f"Unknown delimiter '{choice}'.", "Use auto, comma, tab, semicolon or pipe.")
        text, source = read_source(arg(2))
        if not text.strip():
            fail("Nothing to convert.", "Copy a table from a spreadsheet, or a CSV, first.")

        if choice == "auto":
            try:
                delimiter = csv.Sniffer().sniff(text[:4096], delimiters=",\t;|").delimiter
            except csv.Error:
                delimiter = "\t" if "\t" in text else ","
        else:
            delimiter = DELIMITERS[choice]

        rows = [row for row in csv.reader(io.StringIO(text), delimiter=delimiter) if any(cell.strip() for cell in row)]
        width = max(len(row) for row in rows)
        rows = [[cell.strip().replace("|", "\\|").replace("\n", " ") for cell in row] + [""] * (width - len(row))
                for row in rows]
        sizes = [max([3] + [len(row[column]) for row in rows]) for column in range(width)]


        def line(row: list) -> str:
            return "| " + " | ".join(cell.ljust(sizes[column]) for column, cell in enumerate(row)) + " |"


        table = [line(rows[0]), "| " + " | ".join("-" * size for size in sizes) + " |"] + [line(row) for row in rows[1:]]

        header("CSV to Markdown Table")
        kv("Table", f"{len(rows) - 1} rows × {width} columns")
        kv("Separator", {",": "comma", "\t": "tab", ";": "semicolon", "|": "pipe"}.get(delimiter, delimiter))
        section("Markdown")
        block("\n".join(table))
        print()
        if source == "clipboard":
            copy("\n".join(table) + "\n")
            ok("copied to the clipboard")
        footer({"clipboard": "Paste it into a README, an issue or a pull request", "file": "The file was not changed"}.get(source, COPIED.capitalize()))
        """#),

        ToolboxSource("timestamp.py", #"""
        #!/usr/bin/env python3
        # @name: Timestamp Converter
        # @description: Unix timestamps (seconds or milliseconds) to dates and back; no argument shows now
        # @arg value?: text -- A Unix time like 1714564800, or a date like 2024-05-01T12:00:00Z (default: now)

        from datetime import datetime, timezone

        \#(ToolboxSnippets.pythonUI)


        def relative(moment: datetime) -> str:
            seconds = int((moment - datetime.now(timezone.utc)).total_seconds())
            for unit, size in (("day", 86400), ("hour", 3600), ("minute", 60)):
                if abs(seconds) >= size:
                    count = abs(seconds) // size
                    text = f"{count} {unit}{'' if count == 1 else 's'}"
                    return f"in {text}" if seconds > 0 else f"{text} ago"
            return "now"


        header("Timestamp Converter")
        value = " ".join(sys.argv[1:]).strip()
        if not value:
            moment = datetime.now(timezone.utc)
        elif value.lstrip("-").replace(".", "", 1).isdigit():
            number = float(value)
            if abs(number) > 1e11:  # too big for seconds: milliseconds
                number /= 1000
            moment = datetime.fromtimestamp(number, timezone.utc)
        else:
            try:
                parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
            except ValueError:
                usage(f"Couldn't read {value!r}.", "Try 1714564800, 1714564800000 or 2024-05-01T12:00:00Z")
            moment = parsed if parsed.tzinfo else parsed.astimezone()

        kv("Unix", int(moment.timestamp()))
        kv("Unix ms", int(moment.timestamp() * 1000))
        kv("UTC", moment.astimezone(timezone.utc).isoformat(timespec="seconds"))
        kv("Local", f"{moment.astimezone():%Y-%m-%d %H:%M:%S %Z (%z)}")
        kv("Relative", relative(moment))
        print()
        footer("The time now" if not value else f"Converted from {value}")
        """#),

        ToolboxSource("hash.sh", #"""
        #!/bin/zsh
        # @name: Hash File or Text
        # @description: MD5, SHA-1 and SHA-256 of a file, some text, or the clipboard
        # @arg input?: text -- A file's path, or some text (default: the clipboard)

        \#(ToolboxSnippets.ui)
        \#(ToolboxSnippets.pasteInput)

        set -uo pipefail

        header "Hash File or Text"
        if (( $# == 1 )) && [[ -f "$1" ]]; then
          target="$1"
          label="${1/#$HOME/~}"
        else
          target=$(mktemp)
          trap 'rm -f "$target"' EXIT
          if (( $# > 0 )); then print -rn -- "$*" > "$target"; label="the text given"; else paste_input > "$target"; label=$INPUT_NAME; fi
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

        ToolboxSource("uuid.sh", #"""
        #!/bin/zsh
        # @name: Generate UUID
        # @description: Fresh lowercase UUIDs, copied to the clipboard
        # @arg count?: number = 1 -- How many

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

        // MARK: - Editing and generating

        ToolboxSource("convert-case.py", #"""
        #!/usr/bin/env python3
        # @name: Convert Case
        # @description: Shows text (or the clipboard) as camelCase, snake_case, kebab-case, PascalCase, CONSTANT_CASE and more, with counts; name a case to copy it
        # @arg style?: camel|pascal|snake|kebab|constant|dot|title|sentence|upper|lower -- The case to use (default: show them all)
        # @arg text?: text -- The text (default: the clipboard)

        import re

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonArgs)
        \#(ToolboxSnippets.pythonClipboard)

        # Words in any style: "parseHTTPResponse", "user_id", "max-width" and "Hello world" all split.
        WORD = re.compile(r"[A-Z]+(?![a-z])|[A-Z]?[a-z]+|\d+")
        CASES = {
            "camel": lambda words: words[0].lower() + "".join(word.capitalize() for word in words[1:]),
            "pascal": lambda words: "".join(word.capitalize() for word in words),
            "snake": lambda words: "_".join(word.lower() for word in words),
            "kebab": lambda words: "-".join(word.lower() for word in words),
            "constant": lambda words: "_".join(word.upper() for word in words),
            "dot": lambda words: ".".join(word.lower() for word in words),
            "title": lambda words: " ".join(word.capitalize() for word in words),
            "sentence": lambda words: " ".join(word.lower() for word in words).capitalize(),
        }


        def convert(text: str, case: str) -> str:
            """Each line on its own, so a list of names converts in one go."""
            if case in ("upper", "lower"):
                return text.upper() if case == "upper" else text.lower()
            return "\n".join(CASES[case](WORD.findall(line)) if WORD.search(line) else line for line in text.splitlines())


        header("Convert Case")
        arguments = words()
        case = arguments.pop(0) if arguments and arguments[0] in (*CASES, "upper", "lower") else None
        text = " ".join(arguments) or paste()
        if not WORD.search(text):
            fail(f"No words to convert: no text given, and {INPUT_NAME} has none.", "Copy a name like userAccountId, or pass it.")

        if case:
            result = convert(text, case)
            copy(result)
            block(result)
            print()
            footer(f"{case} · {COPIED}")
            sys.exit(0)

        first = next(line for line in text.splitlines() if WORD.search(line))
        for name in (*CASES, "upper", "lower"):
            print(f"   {DIM}{name:<9}{RESET} {convert(first, name)}")
        section("Counts")
        kv("Characters", len(text))
        kv("Words", len(text.split()))
        kv("Lines", len(text.splitlines()))
        print()
        lines = len([line for line in text.splitlines() if line.strip()])
        footer(f"Pass a case to copy it, e.g. snake{' · converts all ' + str(lines) + ' lines' if lines > 1 else ''}")
        """#),

        ToolboxSource("sort-lines.py", #"""
        #!/usr/bin/env python3
        # @name: Sort and Dedupe Lines
        # @description: Sort, de-duplicate or reverse the lines you copied and put the result back on the clipboard, or read a file instead
        # @arg mode?: sort|unique|sort-unique|natural|reverse = sort-unique -- What to do with the lines
        # @arg file?: file -- A file to read instead of the clipboard (it is never changed)

        from __future__ import annotations

        import re

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonClipboard)

        \#(ToolboxSnippets.pythonArgs)

        \#(ToolboxSnippets.pythonSource)

        MODES = ("sort", "unique", "sort-unique", "natural", "reverse")


        def natural_key(line: str) -> list:
            return [int(part) if part.isdigit() else part.lower() for part in re.split(r"(\d+)", line)]


        def first_of_each(lines: list) -> list:
            seen = set()
            return [line for line in lines if not (line in seen or seen.add(line))]


        def alphabetical(lines) -> list:
            return sorted(lines, key=lambda line: (line.lower(), line))


        mode = arg(1, "sort-unique")
        if mode not in MODES:
            usage(f"Unknown mode '{mode}'.", "Use one of: " + ", ".join(MODES))
        text, source = read_source(arg(2))
        lines = text.splitlines()
        if not any(line.strip() for line in lines):
            fail("Nothing to work on.", "Copy some lines first, or pass a file.")

        if mode == "sort":
            result = alphabetical(lines)
        elif mode == "unique":
            result = first_of_each(lines)
        elif mode == "sort-unique":
            result = alphabetical(set(lines))
        elif mode == "natural":
            result = sorted(lines, key=natural_key)
        else:
            result = list(reversed(lines))

        header("Sort and Dedupe Lines")
        kv("Mode", mode)
        kv("Lines", f"{len(lines)} → {len(result)}")
        removed = len(lines) - len(result)
        if mode in ("unique", "sort-unique"):
            if removed:
                ok(f"{removed} duplicate line{'' if removed == 1 else 's'} removed")
            else:
                tip("No duplicates")
        section("Result")
        for line in result[:10]:
            item(clip(line, 70))
        if len(result) > 10:
            note(f"…and {len(result) - 10} more")
        print()
        if source == "clipboard":
            copy("\n".join(result) + ("\n" if text.endswith("\n") else ""))
            ok("copied back to the clipboard")
        footer({"clipboard": "Paste it wherever you need it", "file": "The file was not changed"}.get(source, COPIED.capitalize()))
        """#),

        ToolboxSource("text-stats.py", #"""
        #!/usr/bin/env python3
        # @name: Text Stats
        # @description: Words, lines, sentences, reading time and the most used words in the text you copied, or in a file
        # @arg file?: file -- A file to read instead of the clipboard

        from __future__ import annotations

        import collections
        import math
        import re

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonClipboard)

        \#(ToolboxSnippets.pythonArgs)

        \#(ToolboxSnippets.pythonSource)

        text, source = read_source(arg(1))
        if not text.strip():
            fail("Nothing to count.", "Copy some text first, or pass a file.")

        words = text.split()
        lines = text.splitlines()
        paragraphs = [block for block in re.split(r"\n\s*\n", text) if block.strip()]
        sentences = [part for part in re.split(r"[.!?]+(?:\s|$)", text.strip()) if part.strip()]
        counts = collections.Counter(
            word for word in (re.sub(r"^\W+|\W+$", "", token).lower() for token in words) if len(word) > 3
        )
        minutes = max(1, math.ceil(len(words) / 220))
        without_spaces = len(re.sub(r"\s", "", text))

        header("Text Stats")
        kv("Source", "piped text" if source == "piped" else source)
        section("Size")
        kv("Words", f"{len(words):,}")
        kv("Characters", f"{len(text):,}")
        kv("No spaces", f"{without_spaces:,}")
        kv("Bytes", f"{len(text.encode('utf-8')):,}")
        section("Structure")
        kv("Lines", f"{len(lines):,}")
        kv("Paragraphs", f"{len(paragraphs):,}")
        kv("Sentences", f"{len(sentences):,}")
        kv("Longest", f"{max(len(line) for line in lines):,} characters in one line")
        section("Time")
        kv("Reading", f"about {minutes} min at 220 words a minute")
        kv("Speaking", f"about {max(1, math.ceil(len(words) / 150))} min at 150 words a minute")
        if counts:
            section("Most used words (4 letters or more)")
            for word, count in counts.most_common(5):
                item(f"{word}  {DIM}{count}×{RESET}")
        print()
        footer("Counted on this Mac. Nothing was copied or changed")
        """#),

        ToolboxSource("regex-test.py", #"""
        #!/usr/bin/env python3
        # @name: Regex Tester
        # @description: Tests a regular expression against text (or the clipboard): the matches with their positions and named or numbered groups, highlighted in context; flags -i, -m and -s go first
        # @arg pattern: text -- The regex, in Python's syntax: named groups are (?P<name>...)
        # @arg text?: text -- The text to test (default: the clipboard)
        # @arg ignore-case?: flag -- Upper and lower case match each other
        # @arg multiline?: flag -- ^ and $ match at the start and end of every line
        # @arg dotall?: flag -- A dot matches line breaks too

        import re
        import signal

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonArgs)
        \#(ToolboxSnippets.pythonClipboard)

        FLAGS = {"-i": (re.IGNORECASE, "ignore case"), "-m": (re.MULTILINE, "multiline"), "-s": (re.DOTALL, "dot matches newline")}
        # What a form adds after the pattern and text; the short ones still work first, as typed in a terminal.
        LONG_FLAGS = {"--ignore-case": FLAGS["-i"], "--multiline": FLAGS["-m"], "--dotall": FLAGS["-s"]}
        MAX_SHOWN = 25
        CONTEXT = 70
        TIME_LIMIT = 5


        def hit(text: str) -> str:
            return f"{BOLD}{CYAN}{text}{RESET}" if RESET else f"[{text}]"


        def show(value: str) -> str:
            return clip(value.replace("\n", "\u21b5"), 56)


        def timed_out(*_) -> None:
            fail(f"That took over {TIME_LIMIT} seconds.", "The pattern probably backtracks badly; simplify nested repeats like (a+)+.")


        header("Regex Tester")
        chosen = [word for word in words() if word in LONG_FLAGS]
        arguments = [word for word in words() if word not in LONG_FLAGS]
        while arguments and arguments[0] in FLAGS:
            chosen.append(arguments.pop(0))
        flags, names = 0, []
        for flag in chosen:
            value, name = FLAGS.get(flag) or LONG_FLAGS[flag]
            if name not in names:
                flags |= value
                names.append(name)
        if not arguments:
            usage("Which pattern? Pass it in quotes, then the text to test (or copy the text first).",
                  'e.g. "(?P<year>\\d{4})-(\\d{2})" 2024-05-01 · flags -i -m -s go before the pattern')
        try:
            regex = re.compile(arguments[0], flags)
        except re.error as error:
            fail(f"That regex doesn't compile: {error}", "Python's re syntax: named groups are (?P<name>...)")
        text = " ".join(arguments[1:]) or paste()
        if not text:
            fail(f"Nothing to test: no text given, and {INPUT_NAME} is empty.")

        signal.signal(signal.SIGALRM, timed_out)
        signal.alarm(TIME_LIMIT)
        matches = list(regex.finditer(text))
        signal.alarm(0)

        kv("Pattern", arguments[0])
        kv("Flags", ", ".join(names) or "none")
        kv("Text", f"{len(text)} characters, {len(text.splitlines()) or 1} line(s)")
        print()
        if not matches:
            warn("No match.")
            print()
            footer("Try -i for case, or loosen the pattern")
            sys.exit(0)

        # The text with every match picked out, so you see what the pattern grabbed.
        marked, end = "", 0
        for match in matches:
            marked += text[end:match.start()] + hit(match.group())
            end = match.end()
        marked += text[end:]
        if len(marked) <= 600:
            section("In context")
            block(marked)

        section("Matches")
        names_by_index = {index: name for name, index in regex.groupindex.items()}
        for number, match in enumerate(matches[:MAX_SHOWN], 1):
            position = f"{match.start()}\u2013{match.end()}" if match.end() > match.start() else f"{match.start()}"
            ok(f"{BOLD}{show(match.group())}{RESET}  {DIM}at {position}{RESET}" if RESET else f"{show(match.group())}  at {position}")
            for index, value in enumerate(match.groups(), 1):
                label = names_by_index.get(index, str(index))
                shown = show(value) if value is not None else f"{DIM}no match{RESET}"
                print(f"        {DIM}{label:<10}{RESET} {shown}")
        print()
        extra = f" · showing the first {MAX_SHOWN}" if len(matches) > MAX_SHOWN else ""
        footer(f"{len(matches)} match{'es' if len(matches) != 1 else ''}{extra}")
        """#),

        ToolboxSource("password.sh", #"""
        #!/bin/zsh
        # @name: Password
        # @description: A strong password or a memorable passphrase, copied to the clipboard and marked private so clipboard managers skip it
        # @arg style?: characters|words = characters -- Random characters, or words that are easier to type
        # @arg length?: number -- Characters (8 to 128, default 24) or words (3 to 12, default 5)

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
        style=${1:-characters} size=${2:-}
        # The older form, still fine from a terminal: just a length.
        [[ $style == <-> ]] && { size=$style; style=characters; }
        case $style in
          words)
            size=${size:-5}
            [[ $size == <3-12> ]] || usage "Use 3 to 12 words."
            make_passphrase $size ;;
          characters)
            size=${size:-24}
            [[ $size == <8-128> ]] || usage "Use 8 to 128 characters."
            make_password $size ;;
          *) usage "Not a style: $style" "Use characters or words." ;;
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
        footer "Paste it into your password manager, then copy something else to clear it"
        """#),

        // MARK: - Converters and look-ups

        ToolboxSource("color-converter.py", #"""
        #!/usr/bin/env python3
        # @name: Color Converter
        # @description: Converts a colour between hex, RGB and HSL, with ready-to-paste Swift, SwiftUI and CSS, plus WCAG contrast on white and black; name a format to copy it
        # @arg color?: text -- Like #ff8800, rgb(255,136,0) or hsl(32,100%,50%) (default: the clipboard)
        # @arg format?: hex|rgb|hsl|swift|swiftui|css -- Show and copy only this format

        import colorsys
        import re

        \#(ToolboxSnippets.pythonUI)

        \#(ToolboxSnippets.pythonArgs)
        \#(ToolboxSnippets.pythonClipboard)

        FORMATS = ("hex", "rgb", "hsl", "swift", "swiftui", "css")
        NUMBER = r"\s*(-?[\d.]+)(%?)\s*"


        def parse(text: str):
            """(red, green, blue, alpha) as 0-255 integers and a 0-1 alpha, or None."""
            text = text.strip().lower()
            hexa = re.fullmatch(r"#?([0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})", text)
            if hexa:
                digits = hexa.group(1)
                if len(digits) in (3, 4):
                    digits = "".join(char * 2 for char in digits)
                values = [int(digits[index:index + 2], 16) for index in range(0, len(digits), 2)]
                return (*values[:3], values[3] / 255 if len(values) == 4 else 1.0)
            function = re.fullmatch(r"(rgba?|hsla?)\(([^)]*)\)", text)
            if not function:
                return None
            parts = [part for part in re.split(r"[,/\s]+", function.group(2).strip()) if part]
            if len(parts) not in (3, 4):
                return None
            try:
                numbers = [float(part.rstrip("%deg")) for part in parts]
            except ValueError:
                return None
            alpha = numbers[3] / (100 if parts[3].endswith("%") else 1) if len(numbers) == 4 else 1.0
            if function.group(1).startswith("rgb"):
                channels = [number * 2.55 if part.endswith("%") else number for number, part in zip(numbers[:3], parts)]
            else:
                red, green, blue = colorsys.hls_to_rgb((numbers[0] % 360) / 360, numbers[2] / 100, numbers[1] / 100)
                channels = [red * 255, green * 255, blue * 255]
            return (*[max(0, min(255, round(channel))) for channel in channels], max(0.0, min(1.0, alpha)))


        def luminance(red: int, green: int, blue: int) -> float:
            def linear(channel: int) -> float:
                value = channel / 255
                return value / 12.92 if value <= 0.03928 else ((value + 0.055) / 1.055) ** 2.4
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)


        def contrast(first: float, second: float) -> float:
            lighter, darker = max(first, second), min(first, second)
            return (lighter + 0.05) / (darker + 0.05)


        def grade(ratio: float) -> str:
            if ratio >= 7:
                return f"{GREEN}AAA{RESET}"
            if ratio >= 4.5:
                return f"{GREEN}AA{RESET}"
            if ratio >= 3:
                return f"{AMBER}AA large text only{RESET}"
            return f"{RED}fails{RESET}"


        header("Color Converter")
        arguments = words()
        wanted = arguments.pop().lower() if arguments and arguments[-1].lower() in FORMATS else None
        source = " ".join(arguments) or paste()
        parsed = parse(source)
        if not parsed:
            usage("That isn't a colour I can read.", "Try #ff8800, rgb(255, 136, 0) or hsl(32, 100%, 50%) · or copy one first")
        red, green, blue, alpha = parsed
        hue, lightness, saturation = colorsys.rgb_to_hls(red / 255, green / 255, blue / 255)
        opaque = alpha >= 0.999
        hex_text = f"#{red:02X}{green:02X}{blue:02X}" + ("" if opaque else f"{round(alpha * 255):02X}")
        rgb_text = f"rgb({red}, {green}, {blue})" if opaque else f"rgba({red}, {green}, {blue}, {alpha:.2f})"
        hsl_core = f"{round(hue * 360)}, {round(saturation * 100)}%, {round(lightness * 100)}%"
        hsl_text = f"hsl({hsl_core})" if opaque else f"hsla({hsl_core}, {alpha:.2f})"
        parts = f"red: {red / 255:.3f}, green: {green / 255:.3f}, blue: {blue / 255:.3f}"
        swift_text = f"UIColor({parts}, alpha: {alpha:.3f})"
        swiftui_text = f"Color({parts}" + ("" if opaque else f", opacity: {alpha:.3f}") + ")"
        results = {"hex": hex_text, "rgb": rgb_text, "hsl": hsl_text, "swift": swift_text, "swiftui": swiftui_text, "css": hex_text.lower()}

        if RESET:
            print(f"\n   \x1b[48;2;{red};{green};{blue}m{' ' * 24}{RESET}")
        for label in ("hex", "rgb", "hsl", "swift", "swiftui"):
            kv({"swift": "UIColor", "swiftui": "SwiftUI"}.get(label, label.upper()), results[label])
        kv("CSS", f"color: {results['css']};")

        white, black = contrast(luminance(red, green, blue), 1.0), contrast(luminance(red, green, blue), 0.0)
        section("Contrast (WCAG)")
        kv("On white", f"{white:5.2f} : 1   {grade(white)}")
        kv("On black", f"{black:5.2f} : 1   {grade(black)}")
        print()
        if wanted:
            copy(results[wanted])
            footer(f"{results[wanted]} · {COPIED}" if PIPED else f"Copied {results[wanted]}")
        else:
            footer("Add hex, rgb, hsl, swift, swiftui or css to copy that format")
        """#),

        ToolboxSource("cron-explain.py", #"""
        #!/usr/bin/env python3
        # @name: Explain Cron
        # @description: What a cron expression means field by field, and the next five times it runs
        # @arg expression: text -- A cron expression such as "*/15 9-17 * * 1-5", or @daily

        from __future__ import annotations

        import datetime

        \#(ToolboxSnippets.pythonUI)

        ALIASES = {
            "@yearly": "0 0 1 1 *", "@annually": "0 0 1 1 *", "@monthly": "0 0 1 * *", "@weekly": "0 0 * * 0",
            "@daily": "0 0 * * *", "@midnight": "0 0 * * *", "@hourly": "0 * * * *",
        }
        MONTHS = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        DAYS = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        FIELDS = [("minute", 0, 59, None, "minute"), ("hour", 0, 23, None, "hour"), ("date", 1, 31, None, "day"),
                  ("month", 1, 12, MONTHS, "month"), ("weekday", 0, 7, DAYS, "weekday")]
        EXAMPLE = 'Example: */15 9-17 * * 1-5  (every 15 minutes, 9 to 5, weekdays)'


        def number(text: str, low: int, names) -> int:
            lowered = text.lower()
            if names and lowered in names:
                return names.index(lowered) + (1 if names is MONTHS else 0)
            if not text.isdigit():
                raise ValueError(f"'{text}' is not a number" + (" or a name" if names else ""))
            return int(text)


        def expand(text: str, low: int, high: int, names) -> set:
            values = set()
            for part in text.split(","):
                step_text = None
                if "/" in part:
                    part, step_text = part.split("/", 1)
                    if not step_text.isdigit() or int(step_text) == 0:
                        raise ValueError(f"the step '/{step_text}' must be a positive number")
                step = int(step_text) if step_text else 1
                if part in ("*", ""):
                    start, end = low, high
                elif "-" in part:
                    first, last = part.split("-", 1)
                    start, end = number(first, low, names), number(last, low, names)
                else:
                    start = number(part, low, names)
                    end = high if step_text else start
                if not (low <= start <= high and low <= end <= high) or start > end:
                    raise ValueError(f"'{part}' is outside {low}-{high}")
                values.update(range(start, end + 1, step))
            return values


        def describe(text: str, values: set, unit: str, names) -> str:
            if text == "*":
                return f"every {unit}"
            if text.startswith("*/"):
                return f"every {text[2:]} {unit}s ({len(values)} times)"
            labels = []
            for value in sorted(values):
                labels.append(names[value % len(names) - (1 if names is MONTHS else 0)].title() if names else str(value))
            return ", ".join(labels)


        def next_runs(sets: list, restricted: tuple, count: int) -> list:
            minutes, hours, days, months, weekdays = (sorted(values) for values in sets)
            day_restricted, weekday_restricted = restricted
            now = datetime.datetime.now().replace(second=0, microsecond=0) + datetime.timedelta(minutes=1)
            found = []
            for offset in range(366 * 6):
                day = (now + datetime.timedelta(days=offset)).date()
                if day.month not in months:
                    continue
                by_date, by_weekday = day.day in days, (day.weekday() + 1) % 7 in weekdays
                # Like cron: when both day fields are restricted, either one matching is enough.
                matches = (by_date or by_weekday) if day_restricted and weekday_restricted else (by_date and by_weekday)
                if not matches:
                    continue
                for hour in hours:
                    for minute in minutes:
                        moment = datetime.datetime(day.year, day.month, day.day, hour, minute)
                        if moment >= now:
                            found.append(moment)
                            if len(found) == count:
                                return found
            return found


        header("Explain Cron")
        expression = " ".join(sys.argv[1:]).strip().strip("\"'")
        if not expression:
            usage("Give a cron expression.", EXAMPLE)
        expression = ALIASES.get(expression.lower(), expression)
        parts = expression.split()
        if len(parts) != 5:
            usage(f"A cron expression has 5 fields, and this has {len(parts)}.", "minute hour day-of-month month day-of-week", EXAMPLE)

        sets = []
        note(expression)
        section("Fields")
        for text, (name, low, high, names, unit) in zip(parts, FIELDS):
            try:
                values = expand(text, low, high, names)
            except ValueError as error:
                fail(f"The {name} field '{text}' is not valid: {error}.", EXAMPLE)
            if name == "weekday":
                values = {value % 7 for value in values}
            sets.append(values)
            kv(name, f"{text:<10} {describe(text, values, unit, names)}")

        runs = next_runs(sets, (not parts[2].startswith("*"), not parts[4].startswith("*")), 5)
        section("Next runs")
        if not runs:
            warn("It never runs: no date in the next six years matches.")
        now = datetime.datetime.now()
        for moment in runs:
            minutes_away = int((moment - now).total_seconds() // 60)
            away = f"in {minutes_away // 1440}d {minutes_away % 1440 // 60}h" if minutes_away >= 1440 else (
                f"in {minutes_away // 60}h {minutes_away % 60}m" if minutes_away >= 60 else f"in {minutes_away}m")
            item(f"{moment:%a %Y-%m-%d %H:%M}   {away}")
        print()
        footer("Times are in this Mac's time zone")
        """#),

        ToolboxSource("date-calc.py", #"""
        #!/usr/bin/env python3
        # @name: Date Calculator
        # @description: Days until or since a date, a date plus or minus days, weeks, months or years, and the gap between two dates
        # @arg when: text -- A date (2026-12-25), an offset (+90d, -2w, +3m, +1y), a date and an offset (2026-01-31 +1m), or two dates

        from __future__ import annotations

        import calendar
        import datetime
        import re

        \#(ToolboxSnippets.pythonUI)

        FORMATS = ("%Y-%m-%d", "%Y/%m/%d")
        OFFSET = re.compile(r"^([+-])(\d+)([dwmy])$", re.IGNORECASE)
        EXAMPLE = "Examples: 2026-12-25   +90d   2026-01-31 +1m   2026-01-01 2026-12-02"
        today = datetime.date.today()


        def plural(amount: int, word: str) -> str:
            return f"{amount} {word}" + ("" if amount == 1 else "s")


        def parse_date(text: str):
            word = text.lower()
            if word in ("today", "now"):
                return today
            if word == "tomorrow":
                return today + datetime.timedelta(days=1)
            if word == "yesterday":
                return today - datetime.timedelta(days=1)
            for pattern in FORMATS:
                try:
                    return datetime.datetime.strptime(text, pattern).date()
                except ValueError:
                    pass
            return None


        def add_months(day: datetime.date, months: int) -> datetime.date:
            year, month = divmod(day.year * 12 + day.month - 1 + months, 12)
            month += 1
            return datetime.date(year, month, min(day.day, calendar.monthrange(year, month)[1]))


        def apply_offset(day: datetime.date, token: str):
            match = OFFSET.match(token)
            if not match:
                return None
            amount = (-1 if match.group(1) == "-" else 1) * int(match.group(2))
            unit = match.group(3).lower()
            try:
                if unit == "d":
                    return day + datetime.timedelta(days=amount)
                if unit == "w":
                    return day + datetime.timedelta(weeks=amount)
                return add_months(day, amount * (12 if unit == "y" else 1))
            except (ValueError, OverflowError):
                fail("That date is out of range.", "Dates run from the year 1 to 9999.")


        def relative(day: datetime.date) -> str:
            delta = (day - today).days
            if delta == 0:
                return "today"
            return f"in {plural(delta, 'day')}" if delta > 0 else f"{plural(-delta, 'day')} ago"


        def show(label: str, day: datetime.date) -> None:
            kv(label, f"{day.isoformat()}  {day.strftime('%A')}")
            kv("", f"{relative(day)} · week {day.isocalendar()[1]} · day {day.timetuple().tm_yday} of the year")


        def business_days(start: datetime.date, end: datetime.date) -> int:
            return sum(1 for step in range((end - start).days) if (start + datetime.timedelta(days=step)).weekday() < 5)


        def calendar_gap(start: datetime.date, end: datetime.date) -> str:
            months = (end.year - start.year) * 12 + end.month - start.month
            if end.day < start.day:
                months -= 1
            days = (end - add_months(start, months)).days
            parts = []
            if months // 12:
                parts.append(plural(months // 12, "year"))
            if months % 12:
                parts.append(plural(months % 12, "month"))
            if days or not parts:
                parts.append(plural(days, "day"))
            return ", ".join(parts)


        tokens = " ".join(sys.argv[1:]).split()
        if not tokens or len(tokens) > 2:
            usage("Give me a date, an offset, or two dates.", EXAMPLE)

        first = parse_date(tokens[0])
        second = moved = None
        if len(tokens) == 1:
            if first is None:
                moved = apply_offset(today, tokens[0])
                if moved is None:
                    usage(f"I can't read '{tokens[0]}'.", EXAMPLE)
        elif first is None:
            usage(f"I can't read '{tokens[0]}'.", EXAMPLE)
        else:
            second = parse_date(tokens[1])
            if second is None:
                moved = apply_offset(first, tokens[1])
                if moved is None:
                    usage(f"I can't read '{tokens[1]}'.", EXAMPLE)

        header("Date Calculator")
        if len(tokens) == 1 and first is not None:
            show("Date", first)
        elif len(tokens) == 1:
            kv("Start", f"today, {today.isoformat()}")
            kv("Offset", tokens[0])
            show("Date", moved)
        elif second is not None:
            start, end = sorted((first, second))
            days = (end - start).days
            kv("From", f"{start.isoformat()}  {start.strftime('%A')}")
            kv("To", f"{end.isoformat()}  {end.strftime('%A')}")
            section("Between them")
            kv("Days", f"{days:,}" + ("" if first <= second else "  (second date is earlier)"))
            kv("Weeks", f"{days // 7:,} weeks {days % 7} days")
            kv("Calendar", calendar_gap(start, end))
            kv("Working", f"{business_days(start, end):,} weekdays, Monday to Friday, counting the first day")
        else:
            kv("Start", f"{first.isoformat()}  {first.strftime('%A')}")
            kv("Offset", tokens[1])
            show("Result", moved)
        print()
        footer("Calendar days in this Mac's time zone; weekdays are Monday to Friday, without holidays")
        """#),

        ToolboxSource("unit-convert.py", #"""
        #!/usr/bin/env python3
        # @name: Unit Converter
        # @description: A file size or a duration in every unit that matters: 1.5GB or 512MiB, 90m or 2h30m
        # @arg value: text -- A size (1.5GB, 512MiB, 4096) or a duration (90m, 2h30m, 3d, 1500ms)

        from __future__ import annotations

        import re

        \#(ToolboxSnippets.pythonUI)

        SIZES = {
            "b": 1, "kb": 1000, "mb": 1000 ** 2, "gb": 1000 ** 3, "tb": 1000 ** 4, "pb": 1000 ** 5,
            "kib": 1024, "mib": 1024 ** 2, "gib": 1024 ** 3, "tib": 1024 ** 4, "pib": 1024 ** 5,
        }
        TIMES = {"ms": 0.001, "s": 1, "sec": 1, "secs": 1, "m": 60, "min": 60, "mins": 60, "h": 3600, "hr": 3600,
                 "hrs": 3600, "d": 86400, "w": 604800}
        EXAMPLE = "Examples: 1.5GB   512MiB   4096   90m   2h30m   3d   1500ms"


        def trim(number: float) -> str:
            return f"{number:,.3f}".rstrip("0").rstrip(".")


        def parse_duration(text: str):
            parts = re.findall(r"(\d+(?:\.\d+)?)\s*([a-z]+)", text.lower())
            leftover = re.sub(r"(\d+(?:\.\d+)?)\s*([a-z]+)", "", text.lower()).strip()
            if not parts or leftover or any(unit not in TIMES for _, unit in parts):
                return None
            return sum(float(amount) * TIMES[unit] for amount, unit in parts)


        def clock(seconds: float) -> str:
            remaining = int(round(seconds))
            pieces = []
            for label, length in (("w", 604800), ("d", 86400), ("h", 3600), ("m", 60)):
                if remaining >= length:
                    pieces.append(f"{remaining // length}{label}")
                    remaining %= length
            if remaining or not pieces:
                pieces.append(f"{remaining}s")
            return " ".join(pieces)


        text = " ".join(sys.argv[1:]).strip()
        if not text:
            usage("Give me a size or a duration.", EXAMPLE)

        size = re.fullmatch(r"([\d.,]+)\s*([a-zA-Z]*)", text)
        unit = size.group(2).lower() or "b" if size else ""
        total = seconds = None
        if size and unit in SIZES:
            try:
                total = float(size.group(1).replace(",", "")) * SIZES[unit]
            except ValueError:
                usage(f"I can't read '{text}'.", EXAMPLE)
        else:
            seconds = parse_duration(text)
            if seconds is None:
                usage(f"I can't read '{text}'.", EXAMPLE)

        header("Unit Converter")
        kv("Input", text)
        if total is not None:
            section("Exact")
            kv("bytes", f"{int(round(total)):,}")
            section("Decimal, powers of 1000 (what disks and networks quote)")
            for name, key in (("KB", "kb"), ("MB", "mb"), ("GB", "gb"), ("TB", "tb")):
                kv(name, trim(total / SIZES[key]))
            section("Binary, powers of 1024 (what operating systems report)")
            for name, key in (("KiB", "kib"), ("MiB", "mib"), ("GiB", "gib"), ("TiB", "tib")):
                kv(name, trim(total / SIZES[key]))
        else:
            section("In one unit")
            for name, key in (("ms", "ms"), ("seconds", "s"), ("minutes", "m"), ("hours", "h"), ("days", "d"), ("weeks", "w")):
                kv(name, trim(seconds / TIMES[key]))
            section("Written out")
            kv("clock", clock(seconds))
        print()
        footer("KB, MB and GB are powers of 1000; KiB, MiB and GiB are powers of 1024")
        """#),

        ToolboxSource("url-parse.py", #"""
        #!/usr/bin/env python3
        # @name: URL Parser
        # @description: Splits a URL into scheme, host, port, path, fragment and decoded query parameters, flagging tracking ones; reads the clipboard if none is given
        # @arg url?: text -- The URL to take apart (default: the clipboard)

        from urllib.parse import parse_qsl, unquote, urlsplit

        \#(ToolboxSnippets.pythonUI)
        \#(ToolboxSnippets.pythonClipboard)

        TRACKING = ("utm_", "fbclid", "gclid", "dclid", "msclkid", "mc_eid", "igshid", "_hsenc", "ref_src")
        DEFAULT_PORTS = {"http": 80, "https": 443, "ftp": 21, "ssh": 22, "ws": 80, "wss": 443}
        EXAMPLE = "Pass one like https://example.com/search?q=swift"

        header("URL Parser")
        given = " ".join(sys.argv[1:]).strip()
        text = given or paste().strip()
        if not text:
            usage(f"No URL given and none {INPUT_WHERE}.", EXAMPLE)
        raw = text.split()[0]
        parts = urlsplit(raw if "://" in raw else "https://" + raw)
        try:
            port = parts.port
        except ValueError:
            usage(f"The port in {clip(raw, 60)!r} isn't a number from 0 to 65535.")
        if not parts.hostname:
            usage(f"{clip(raw, 60)!r} doesn't look like a URL.", EXAMPLE)

        default_port = DEFAULT_PORTS.get(parts.scheme)
        kv("Scheme", parts.scheme if "://" in raw else f"{parts.scheme} {DIM}(assumed){RESET}")
        kv("Host", parts.hostname)
        if port is not None and port != default_port:
            kv("Port", port)
        elif default_port:
            kv("Port", f"{default_port} {DIM}(the default){RESET}")
        if parts.username:
            kv("User", unquote(parts.username) + (f" {DIM}(and a password){RESET}" if parts.password else ""))
        kv("Path", unquote(parts.path) or "/")
        if parts.fragment:
            kv("Fragment", unquote(parts.fragment))

        query = parse_qsl(parts.query, keep_blank_values=True)
        tracking = [name for name, _ in query if name.lower().startswith(TRACKING)]
        if query:
            section(f"Query ({len(query)})")
            width = min(max(len(name) for name, _ in query), 24)
            for name, value in query:
                colour = AMBER if name in tracking else CYAN
                shown = value if value else f"{DIM}(empty){RESET}"
                print(f"   {colour}{clip(name, 24):<{width}}{RESET}  {shown}")
        print()
        if tracking:
            warn(f"{len(tracking)} tracking parameter{'' if len(tracking) == 1 else 's'} (amber); Clean Clipboard strips them")
        footer(f"From {'the argument' if given else INPUT_NAME}")
        """#),

        ToolboxSource("number-base.py", #"""
        #!/usr/bin/env python3
        # @name: Number Base Converter
        # @description: A number in decimal, hex, binary and octal at once, with the bits it needs and the character it stands for; 0x, 0b and 0o prefixes are understood
        # @arg number: text -- Like 255, 0xff, 0b1111_1111, 0o377 or -42

        \#(ToolboxSnippets.pythonUI)

        WIDTHS = (8, 16, 32, 64)


        def grouped(digits: str, size: int) -> str:
            digits = digits.zfill(-(-len(digits) // size) * size)
            return "_".join(digits[index:index + size] for index in range(0, len(digits), size))


        def read(text: str):
            if text.lstrip("+-").isdigit():
                return int(text, 10), ""
            try:
                return int(text, 0), ""
            except ValueError:
                pass
            try:
                return int(text, 16), "No prefix but it has hex digits, so it was read as hex"
            except ValueError:
                usage(f"Couldn't read {text!r} as a number.", "Use digits, with 0x, 0b or 0o in front for another base")


        header("Number Base Converter")
        given = "".join(sys.argv[1:]).replace("_", "").replace(",", "").strip()
        if not given:
            usage("Give a number.", "Like 255, 0xff, 0b1111_1111 or 0o377")
        value, assumption = read(given)
        magnitude, sign = abs(value), "-" if value < 0 else ""

        kv("Decimal", value)
        kv("Hex", f"{sign}0x{magnitude:X}")
        kv("Binary", f"{sign}0b{grouped(format(magnitude, 'b'), 4)}")
        kv("Octal", f"{sign}0o{magnitude:o}")
        if value >= 0:
            width = next((size for size in WIDTHS if value < 2 ** size), 0)
            kv("Bits", f"{max(value.bit_length(), 1)} used" + (f", fits in {width}-bit unsigned" if width else ", more than 64"))
            if width:
                kv("Bytes", " ".join(f"{byte:02X}" for byte in value.to_bytes(max(1, (value.bit_length() + 7) // 8), "big")))
        else:
            width = next((size for size in WIDTHS if value >= -(2 ** (size - 1))), 0)
            if width:
                kv(f"{width}-bit", f"0x{value & (2 ** width - 1):0{width // 4}X} {DIM}(two's complement){RESET}")
            else:
                kv("Bits", "more than 64")
        if 32 <= value <= 0x10FFFF and not 0xD800 <= value <= 0xDFFF and chr(value).isprintable():
            kv("Character", f"{chr(value)}  {DIM}U+{value:04X}{RESET}")
        print()
        if assumption:
            note(assumption)
        footer("Prefix with 0x, 0b or 0o to give another base")
        """#),
    ]
}
