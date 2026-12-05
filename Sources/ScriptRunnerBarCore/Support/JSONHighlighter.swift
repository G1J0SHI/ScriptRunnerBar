import Foundation

/// Colours pretty-printed JSON: keys, strings, numbers and the three literals.
public enum JSONHighlighter {
    private static let keyColor = ANSIColor.palette(6)
    private static let stringColor = ANSIColor.palette(2)
    private static let numberColor = ANSIColor.palette(3)
    private static let literalColor = ANSIColor.palette(5)
    private static let literals: Set<String> = ["true", "false", "null"]

    public static func runs(for json: String) -> [StyledText] {
        let characters = Array(json)
        var runs: [StyledText] = []
        var plain = ""
        var index = 0

        func emit(_ text: String, color: ANSIColor?) {
            if color == nil { plain += text; return }
            if !plain.isEmpty { runs.append(StyledText(plain)); plain = "" }
            var style = ANSIStyle.plain
            style.foreground = color
            runs.append(StyledText(text, style: style))
        }

        while index < characters.count {
            let character = characters[index]
            if character == "\"" {
                let end = endOfString(in: characters, from: index)
                emit(String(characters[index..<end]), color: isKey(in: characters, after: end) ? keyColor : stringColor)
                index = end
            } else if character.isNumber || (character == "-" && index + 1 < characters.count && characters[index + 1].isNumber) {
                var end = index + 1
                while end < characters.count, "0123456789+-.eE".contains(characters[end]) { end += 1 }
                emit(String(characters[index..<end]), color: numberColor)
                index = end
            } else if character.isLetter {
                var end = index + 1
                while end < characters.count, characters[end].isLetter { end += 1 }
                let word = String(characters[index..<end])
                emit(word, color: literals.contains(word) ? literalColor : nil)
                index = end
            } else {
                emit(String(character), color: nil)
                index += 1
            }
        }
        if !plain.isEmpty { runs.append(StyledText(plain)) }
        return runs
    }

    /// The index just past the closing quote, or the end of the text when the string never closes.
    private static func endOfString(in characters: [Character], from start: Int) -> Int {
        var index = start + 1
        while index < characters.count {
            if characters[index] == "\\" { index += 2; continue }
            if characters[index] == "\"" { return index + 1 }
            index += 1
        }
        return characters.count
    }

    private static func isKey(in characters: [Character], after end: Int) -> Bool {
        var index = end
        while index < characters.count, characters[index] == " " { index += 1 }
        return index < characters.count && characters[index] == ":"
    }
}
