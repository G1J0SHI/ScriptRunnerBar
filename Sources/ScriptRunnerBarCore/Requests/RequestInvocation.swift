import Foundation

/// Placeholders fill from the Arguments field (`id=42` fills `{{id}}`, other words `{{1}}`, `{{2}}`...),
/// then the environment, then defaults. Unused words still reach curl, so `-v` keeps working.
public struct RequestInvocation: Equatable, Sendable {
    public let curlArguments: [String]
    public let extraArguments: String
    public let missing: [String]

    public init(curl: CurlCommand, environment: [String: String], typed: String) {
        let arguments = curl.runArguments
        let references = arguments.flatMap(Placeholders.references)
        let wanted = Set(references.map(\.name))
        let typedWords = try? ShellWords.split(typed)

        var values = environment
        var leftovers: [String] = []
        var consumedAny = false
        for word in typedWords ?? [] {
            if let (name, value) = Self.assignment(in: word), wanted.contains(name) {
                values[name] = value
                consumedAny = true
            } else {
                leftovers.append(word)
            }
        }
        let positions = wanted.compactMap { Int($0) }.filter { $0 > 0 }.sorted()
        var used: Set<Int> = []
        for position in positions where position <= leftovers.count {
            values[String(position)] = leftovers[position - 1]
            used.insert(position - 1)
            consumedAny = true
        }
        let extras = leftovers.enumerated().filter { !used.contains($0.offset) }.map(\.element)

        curlArguments = arguments.map { Placeholders.fill($0, with: values) }
        extraArguments = consumedAny || typedWords == nil
            ? (typedWords == nil ? typed : extras.map(Self.quote).joined(separator: " "))
            : typed
        missing = Placeholders.requiredNames(in: arguments.joined(separator: "\n")).filter { values[$0] == nil }
    }

    /// `name=value`, only for a plausible placeholder name, so `--data a=b` stays itself.
    private static func assignment(in word: String) -> (String, String)? {
        guard let equals = word.firstIndex(of: "="), equals != word.startIndex else { return nil }
        let name = String(word[..<equals])
        guard name.allSatisfy({ $0.isLetter || $0.isNumber || "_.-".contains($0) }) else { return nil }
        return (name, String(word[word.index(after: equals)...]))
    }

    /// The words were already split, so each goes back to the shell as one inert literal
    /// (same `'\''` escaping as `ShellCommand.quote`).
    private static func quote(_ word: String) -> String {
        "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// What the Arguments field prompts for: the placeholders the environment
    /// doesn't fill, like `<1> id=`. nil when the request needs none.
    public static func hint(for curl: CurlCommand, environment: [String: String]) -> String? {
        let names = Placeholders.requiredNames(in: curl.runArguments.joined(separator: "\n"))
            .filter { environment[$0] == nil }
        guard !names.isEmpty else { return nil }
        return names.map { Int($0) != nil ? "<\($0)>" : "\($0)=" }.joined(separator: " ")
    }
}
