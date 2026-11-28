import Foundation

/// Splits a pasted command line into words the way zsh or bash would, without
/// running any of it: quotes, escapes and line continuations are honoured,
/// `$VAR` stays literal, and anything that would start another command
/// (a pipe, `;`, a redirect, `$(…)`) is refused rather than silently dropped.
enum ShellWords {
    enum SplitError: Error, Equatable {
        case unterminatedQuote
        /// The shell syntax found, such as "|" or "$(…)".
        case unsupported(String)
    }

    static func split(_ text: String) throws -> [String] {
        var scanner = Scanner(Array(text.replacingOccurrences(of: "\r\n", with: "\n")))
        return try scanner.split()
    }

    private struct Scanner {
        private let chars: [Character]
        private var index = 0
        private var words: [String] = []
        private var word = ""
        /// Distinguishes an empty quoted word ('') from no word at all.
        private var inWord = false

        init(_ chars: [Character]) { self.chars = chars }

        private func peek(_ offset: Int = 0) -> Character? {
            index + offset < chars.count ? chars[index + offset] : nil
        }

        private mutating func append(_ text: some StringProtocol) {
            word += text
            inWord = true
        }

        private mutating func endWord() {
            if inWord { words.append(word) }
            word = ""
            inWord = false
        }

        mutating func split() throws -> [String] {
            while let char = peek() {
                switch char {
                case " ", "\t", "\n":
                    endWord()
                    index += 1
                case "\\":
                    index += 1
                    // A backslash before a newline joins the lines.
                    if let next = peek() {
                        if next != "\n" { append(String(next)) }
                        index += 1
                    }
                case "'":
                    try singleQuoted()
                case "\"":
                    try doubleQuoted()
                case "$" where peek(1) == "'":
                    try ansiCQuoted()
                case "$" where peek(1) == "(":
                    throw SplitError.unsupported("$(\u{2026})")
                case "`":
                    throw SplitError.unsupported("`\u{2026}`")
                case "|", ";", "<", ">":
                    throw SplitError.unsupported(String(char))
                case "#" where !inWord:
                    while let next = peek(), next != "\n" { index += 1 }
                default:
                    // `&` is kept: unquoted URLs with `&` are common in pasted examples.
                    append(String(char))
                    index += 1
                }
            }
            endWord()
            return words
        }

        /// '…' keeps everything literally.
        private mutating func singleQuoted() throws {
            index += 1
            guard let end = chars[index...].firstIndex(of: "'") else { throw SplitError.unterminatedQuote }
            append(String(chars[index..<end]))
            index = end + 1
        }

        /// "…" where only \" \\ \$ \` and backslash-newline are escapes.
        private mutating func doubleQuoted() throws {
            index += 1
            inWord = true
            while let char = peek() {
                switch char {
                case "\"":
                    index += 1
                    return
                case "\\" where peek(1).map { "\"\\$`\n".contains($0) } == true:
                    if peek(1) != "\n" { append(String(peek(1)!)) }
                    index += 2
                case "`":
                    throw SplitError.unsupported("`\u{2026}`")
                case "$" where peek(1) == "(":
                    throw SplitError.unsupported("$(\u{2026})")
                default:
                    append(String(char))
                    index += 1
                }
            }
            throw SplitError.unterminatedQuote
        }

        /// $'…', which Chrome's "Copy as cURL" uses for bodies with quotes or newlines.
        private mutating func ansiCQuoted() throws {
            index += 2
            inWord = true
            while let char = peek() {
                index += 1
                if char == "'" { return }
                guard char == "\\", let escape = peek() else {
                    append(String(char))
                    continue
                }
                index += 1
                switch escape {
                case "n": append("\n")
                case "t": append("\t")
                case "r": append("\r")
                case "e", "E": append("\u{1B}")
                case "a": append("\u{07}")
                case "b": append("\u{08}")
                case "f": append("\u{0C}")
                case "v": append("\u{0B}")
                case "x": appendCodePoint(radix: 16, maxDigits: 2)
                case "u": appendCodePoint(radix: 16, maxDigits: 4)
                case "U": appendCodePoint(radix: 16, maxDigits: 8)
                case "0"..."7":
                    index -= 1
                    appendCodePoint(radix: 8, maxDigits: 3)
                default: append(String(escape)) // \\ \' \" \? and unknown escapes
                }
            }
            throw SplitError.unterminatedQuote
        }

        private mutating func appendCodePoint(radix: Int, maxDigits: Int) {
            var digits = ""
            while digits.count < maxDigits, let char = peek(), char.isHexDigit, Int(String(char), radix: radix) != nil {
                digits.append(char)
                index += 1
            }
            if let value = UInt32(digits, radix: radix), let scalar = Unicode.Scalar(value) {
                append(String(Character(scalar)))
            }
        }
    }
}
