import Foundation

/// A request ready to send: its `{{placeholders}}` filled from what was typed
/// in the Arguments field, then the environment, then their own defaults.
///
/// In the field, a word like `id=42` fills `{{id}}`; the other words fill
/// `{{1}}`, `{{2}}` and so on in order. Words no placeholder used are still
/// passed to curl, so `-v` keeps working.
public struct RequestInvocation: Equatable, Sendable {
    /// curl's arguments, placeholders filled in.
    public let curlArguments: [String]
    /// Typed words that filled nothing, for curl to take as extra options.
    /// Quoted if any word was used, so nothing is expanded.
    public let extraArguments: String
    /// Placeholders still without a value.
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
        // Positionals fill {{1}}, {{2}}…; the words they used are not passed on.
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
