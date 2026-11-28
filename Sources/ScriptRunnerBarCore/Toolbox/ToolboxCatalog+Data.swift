extension ToolboxCatalog {
    /// Data formats you meet while debugging: JSON, JWTs and encodings. Input comes from the clipboard.
    static let data: [ToolboxScript] = [
        ToolboxScript(.text, "format-json.py", #"""
        #!/usr/bin/env python3
        # @name: Format JSON
        # @description: Pretty-prints (or minifies) the JSON on the clipboard and copies it back
        # @args: [--minify]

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
        footer(f"{'Minified' if minify else 'Formatted'} · {len(source)} → {len(result)} characters · copied to the clipboard")
        """#),
        ToolboxScript(.text, "json-query.py", #"""
        #!/usr/bin/env python3
        # @name: JSON Query
        # @description: Pulls values out of the JSON on the clipboard with a path like .items[0].name or .users[*].email; no path shows its structure
        # @args: "<path>"  e.g. ".items[0].name", ".users[*].email", ".tags | length"  (quote it; items.0.name needs no quotes)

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
        footer("Shown here only, so the JSON stays on the clipboard for the next query")
        """#),
        ToolboxScript(.text, "decode-jwt.py", #"""
        #!/usr/bin/env python3
        # @name: Decode JWT
        # @description: A JWT's header and claims with readable dates; reads the clipboard if no token is given
        # @args: [token]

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
            usage("That doesn't look like a JWT.", "Expected header.payload.signature, as an argument or on the clipboard.")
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
        ToolboxScript(.text, "encode-decode.py", #"""
        #!/usr/bin/env python3
        # @name: Encode / Decode
        # @description: Base64, Base64URL, URL, HTML entities and hex, for text or the clipboard; decode works out the format by itself; the result is copied
        # @args: encode|decode [base64|base64url|url|html|hex] [text]  (default: base64 to encode; decode detects the format)

        import base64
        import html
        import re
        from urllib.parse import quote, unquote

        \#(ToolboxSnippets.pythonUI)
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
        arguments = sys.argv[1:]
        if not arguments or arguments[0] not in ("encode", "decode"):
            usage("Encode or decode? Pass encode or decode, then optionally a format and the text.",
                  "Formats: base64, base64url, url, html, hex · with no text it uses the clipboard")
        mode, rest = arguments[0], arguments[1:]
        named = rest.pop(0) if rest and rest[0] in LABELS else None
        text = " ".join(rest) or paste()
        if not text.strip():
            fail(f"Nothing to {mode}: no text given, and the clipboard is empty.")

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
        footer(f"{mode.capitalize()}d · copied to the clipboard")
        """#),
    ]
}
