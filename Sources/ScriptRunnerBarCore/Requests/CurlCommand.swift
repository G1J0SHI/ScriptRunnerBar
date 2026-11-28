import Foundation

/// A pasted `curl …` command: the exact arguments curl will get, plus what the
/// app shows about it (method, URL, headers, body). Nothing is ever run through
/// a shell; see `ShellWords`.
public struct CurlCommand: Equatable, Sendable {
    public struct Header: Equatable, Sendable {
        public let name: String
        public let value: String
    }

    public enum ParseError: Error, Equatable, LocalizedError {
        case empty
        case notCurl(String)
        case noURL
        case severalURLs(String, String)
        case missingValue(String)
        case unterminatedQuote
        case unsupported(String)

        public var errorDescription: String? {
            switch self {
            case .empty:
                "Paste a curl command."
            case let .notCurl(first):
                "This starts with \u{201C}\(first)\u{201D}, not curl."
            case .noURL:
                "There\u{2019}s no URL in this command."
            case let .severalURLs(first, second):
                "Two URLs: \u{201C}\(first)\u{201D} and \u{201C}\(second)\u{201D}. A value with spaces needs quotes around it."
            case let .missingValue(option):
                "\(option) needs a value after it."
            case .unterminatedQuote:
                "A quote isn\u{2019}t closed."
            case let .unsupported(syntax):
                "\(syntax) would run more than curl. Keep just the curl command; JSON responses are formatted for you."
            }
        }
    }

    /// Everything after `curl`, as the shell would hand it over.
    public let arguments: [String]
    public let url: String
    public let method: String
    public let headers: [Header]
    /// What's sent as the body, for display: data values joined as curl joins them.
    public let body: String?

    public init(parsing text: String) throws(ParseError) {
        let words: [String]
        do {
            words = try ShellWords.split(text)
        } catch ShellWords.SplitError.unsupported(let syntax) {
            throw .unsupported(syntax)
        } catch {
            throw .unterminatedQuote
        }

        // Tolerate a pasted prompt: "$ curl …".
        let command = words.first == "$" ? Array(words.dropFirst()) : words
        guard let program = command.first else { throw .empty }
        guard program == "curl" || program.hasSuffix("/curl") else { throw .notCurl(program) }

        arguments = Array(command.dropFirst())
        let tokens = try Self.tokens(of: arguments)
        let options = tokens.compactMap(\.option)
        let urls = tokens.compactMap(\.url) + options.filter { $0.name == "url" }.compactMap(\.value)

        guard let url = urls.first else { throw .noURL }
        if urls.count > 1 { throw .severalURLs(urls[0], urls[1]) }
        self.url = url
        method = Self.method(for: options)
        headers = options.compactMap(Self.header(for:))
        body = Self.body(for: options)
    }

    /// "GET api.github.com/users/octocat": a default name and the list subtitle.
    public var summary: String { Self.summary(method: method, url: url) }

    public var host: String? { Self.components(of: url)?.host }

    /// The summary for a URL other than the one typed, say with placeholders filled in.
    public static func summary(method: String, url: String) -> String {
        let components = components(of: url)
        // Decoded, so a {{placeholder}} reads as typed; the port matters for local servers.
        let path = components.map { $0.path == "/" ? "" : $0.path } ?? ""
        let host = components?.host.map { host in components?.port.map { "\(host):\($0)" } ?? host }
        return "\(method) \(host ?? url)\(path)"
    }

    private static func components(of url: String) -> URLComponents? {
        // curl assumes http:// when the scheme is missing; URLComponents doesn't.
        URLComponents(string: url.contains("://") ? url : "http://\(url)")
    }

    /// The arguments without the options that would take over the output, which
    /// the app formats itself: -o, -O, -D, -w, -i, -s and --fail.
    public var runArguments: [String] {
        // Tokens can't fail here: init already walked the same arguments.
        let tokens = (try? Self.tokens(of: arguments)) ?? []
        return tokens.flatMap { token -> [String] in
            switch token {
            case let .url(url): [url]
            case let .option(option):
                Self.outputOptions.contains(option.name) ? [] : [option.spelling] + (option.value.map { [$0] } ?? [])
            }
        }
    }

    // MARK: - Reading the arguments

    private struct Option {
        /// As written: "-X" or "--request".
        let spelling: String
        /// The long name, used for every check: "request".
        let name: String
        let value: String?
    }

    private enum Token {
        case option(Option)
        case url(String)

        var option: Option? { if case let .option(option) = self { option } else { nil } }
        var url: String? { if case let .url(url) = self { url } else { nil } }
    }

    /// Walks the arguments as curl does: options (with their values), clusters
    /// like `-sSL` and `-XPOST`, and plain words, which are URLs.
    private static func tokens(of arguments: [String]) throws(ParseError) -> [Token] {
        var tokens: [Token] = []
        var index = 0

        func value(for spelling: String) throws(ParseError) -> String {
            index += 1
            guard index < arguments.count else { throw .missingValue(spelling) }
            return arguments[index]
        }

        while index < arguments.count {
            let argument = arguments[index]
            if argument.hasPrefix("--"), argument.count > 2 {
                let name = String(argument.dropFirst(2))
                let takesValue = takesValue(name)
                tokens.append(.option(Option(spelling: argument, name: name, value: takesValue ? try value(for: argument) : nil)))
            } else if argument.hasPrefix("-"), argument.count > 1 {
                let letters = Array(argument.dropFirst())
                for (offset, letter) in letters.enumerated() {
                    let spelling = "-\(letter)"
                    let name = shortNames[letter] ?? spelling
                    guard takesValue(name) else {
                        tokens.append(.option(Option(spelling: spelling, name: name, value: nil)))
                        continue
                    }
                    // The rest of the cluster is the value (-XPOST), or the next argument is.
                    let attached = String(letters[(offset + 1)...])
                    let optionValue = attached.isEmpty ? try value(for: spelling) : attached
                    tokens.append(.option(Option(spelling: spelling, name: name, value: optionValue)))
                    break
                }
            } else {
                tokens.append(.url(argument))
            }
            index += 1
        }
        return tokens
    }

    private static func method(for options: [Option]) -> String {
        if let explicit = options.last(where: { $0.name == "request" })?.value { return explicit.uppercased() }
        let names = Set(options.map(\.name))
        if names.contains("head") { return "HEAD" }
        if names.contains("get") { return "GET" }
        if names.contains("upload-file") { return "PUT" }
        return options.contains(where: { isBody($0.name) }) ? "POST" : "GET"
    }

    private static func header(for option: Option) -> Header? {
        guard let value = option.value else { return nil }
        switch option.name {
        case "header":
            let parts = value.split(separator: ":", maxSplits: 1)
            guard let name = parts.first else { return nil }
            let headerValue = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
            return Header(name: name.trimmingCharacters(in: .whitespaces), value: headerValue)
        case "user-agent": return Header(name: "User-Agent", value: value)
        case "referer": return Header(name: "Referer", value: value)
        // Without "=" it names a cookie file rather than giving cookies.
        case "cookie" where value.contains("="): return Header(name: "Cookie", value: value)
        case "user": return Header(name: "Authorization", value: "Basic (\(value.split(separator: ":").first ?? ""))")
        case "oauth2-bearer": return Header(name: "Authorization", value: "Bearer \(value)")
        default: return nil
        }
    }

    private static func body(for options: [Option]) -> String? {
        let parts = options.filter { isBody($0.name) }.compactMap(\.value)
        if parts.isEmpty { return nil }
        let isForm = options.contains { $0.name.hasPrefix("form") }
        return parts.joined(separator: isForm ? "; " : "&")
    }

    private static func isBody(_ name: String) -> Bool {
        name.hasPrefix("data") || name == "json" || name.hasPrefix("form")
    }

    private static func takesValue(_ name: String) -> Bool {
        // curl 8's --expand-data, --expand-header and so on take what the plain option takes.
        let base = name.hasPrefix("expand-") ? String(name.dropFirst(7)) : name
        return base.hasPrefix("data") || longNamesWithValue.contains(base)
    }

    /// Options the app replaces with its own output handling.
    private static let outputOptions: Set<String> = [
        "output", "remote-name", "remote-name-all", "remote-header-name", "output-dir", "create-dirs",
        "dump-header", "write-out", "include", "silent", "show-error", "progress-bar", "no-progress-meter",
        "fail", "fail-with-body", "fail-early",
    ]

    private static let shortNames: [Character: String] = [
        "A": "user-agent", "b": "cookie", "c": "cookie-jar", "C": "continue-at", "d": "data",
        "D": "dump-header", "e": "referer", "E": "cert", "f": "fail", "F": "form", "G": "get",
        "H": "header", "i": "include", "I": "head", "J": "remote-header-name", "k": "insecure",
        "K": "config", "L": "location", "m": "max-time", "o": "output", "O": "remote-name",
        "Q": "quote", "r": "range", "s": "silent", "S": "show-error", "t": "telnet-option",
        "T": "upload-file", "u": "user", "U": "proxy-user", "v": "verbose", "w": "write-out",
        "x": "proxy", "X": "request", "y": "speed-time", "Y": "speed-limit", "z": "time-cond",
    ]

    /// Long options that take a value (from `curl --help all`), apart from the
    /// --data family, which `takesValue` recognises by prefix.
    private static let longNamesWithValue: Set<String> = [
        "abstract-unix-socket", "aws-sigv4", "cacert", "capath", "cert", "cert-type", "ciphers", "config",
        "connect-timeout", "connect-to", "continue-at", "cookie", "cookie-jar", "curves", "dns-servers",
        "dump-header", "expect100-timeout", "form", "form-string", "header", "interface", "json",
        "keepalive-time", "key", "key-type", "limit-rate", "local-port", "max-filesize", "max-redirs",
        "max-time", "noproxy", "oauth2-bearer", "output", "output-dir", "pass", "preproxy", "proxy",
        "proxy-header", "proxy-user", "quote", "range", "referer", "request", "request-target", "resolve",
        "retry", "retry-delay", "retry-max-time", "socks5", "socks5-hostname", "speed-limit", "speed-time",
        "telnet-option", "time-cond", "tls-max", "unix-socket", "upload-file", "url", "url-query", "user",
        "user-agent", "variable", "write-out",
    ]
}
