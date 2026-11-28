extension ToolboxCatalog {
    /// Small text and value converters. With no input they use the clipboard.
    static let text: [ToolboxScript] = [
        ToolboxScript(.text, "convert-case.py", #"""
        #!/usr/bin/env python3
        # @name: Convert Case
        # @description: Shows text (or the clipboard) as camelCase, snake_case, kebab-case, PascalCase, CONSTANT_CASE and more, with counts; name a case to copy it
        # @args: [camel|pascal|snake|kebab|constant|dot|title|sentence|upper|lower] [text]

        import re

        \#(ToolboxSnippets.pythonUI)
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
        arguments = sys.argv[1:]
        case = arguments.pop(0) if arguments and arguments[0] in (*CASES, "upper", "lower") else None
        text = " ".join(arguments) or paste()
        if not WORD.search(text):
            fail("No words to convert: no text given, and the clipboard has none.", "Copy a name like userAccountId, or pass it.")

        if case:
            result = convert(text, case)
            copy(result)
            block(result)
            print()
            footer(f"{case} · copied to the clipboard")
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
        ToolboxScript(.text, "regex-test.py", #"""
        #!/usr/bin/env python3
        # @name: Regex Tester
        # @description: Tests a regular expression against text (or the clipboard): the matches with their positions and named or numbered groups, highlighted in context; flags -i, -m and -s go first
        # @args: [-i] [-m] [-s] "<regex>" [text]  e.g. -i "(?P<year>\d{4})-(\d{2})" 2024-05-01  (quote the regex; with no text it uses the clipboard)

        import re
        import signal

        \#(ToolboxSnippets.pythonUI)
        \#(ToolboxSnippets.pythonClipboard)

        FLAGS = {"-i": (re.IGNORECASE, "ignore case"), "-m": (re.MULTILINE, "multiline"), "-s": (re.DOTALL, "dot matches newline")}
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
        arguments = sys.argv[1:]
        flags, names = 0, []
        while arguments and arguments[0] in FLAGS:
            value, name = FLAGS[arguments.pop(0)]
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
            fail("Nothing to test: no text given, and the clipboard is empty.")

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
        ToolboxScript(.text, "color-converter.py", #"""
        #!/usr/bin/env python3
        # @name: Color Converter
        # @description: Converts a colour between hex, RGB and HSL, with ready-to-paste Swift, SwiftUI and CSS, plus WCAG contrast on white and black; name a format to copy it
        # @args: [#ff8800 | rgb(255,136,0) | hsl(32,100%,50%)] [hex|rgb|hsl|swift|swiftui|css]  (default: the clipboard)

        import colorsys
        import re

        \#(ToolboxSnippets.pythonUI)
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
        arguments = sys.argv[1:]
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
            footer(f"Copied {results[wanted]}")
        else:
            footer("Add hex, rgb, hsl, swift, swiftui or css to copy that format")
        """#),
        ToolboxScript(.text, "timestamp.py", #"""
        #!/usr/bin/env python3
        # @name: Timestamp Converter
        # @description: Unix timestamps (seconds or milliseconds) to dates and back; no argument shows now
        # @args: [1714564800 | 2024-05-01T12:00:00Z]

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
    ]
}
