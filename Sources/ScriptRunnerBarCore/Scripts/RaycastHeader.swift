import Foundation

/// Reads Raycast Script Command headers (`# @raycast.title Foo`), so scripts written for Raycast run here too.
/// Our own `@name`, `@description`, `@confirm` and `@arg` always win over these.
struct RaycastHeader {
    private static let prefix = "@raycast."

    private var title: String?
    private var description: String?
    private var needsConfirmation = false
    private var workingDirectory: String?
    private var arguments: [(index: Int, spec: ArgumentSpec)] = []

    /// True when the line was a Raycast header, whether or not its value was usable.
    mutating func read(_ body: String) -> Bool {
        guard body.lowercased().hasPrefix(Self.prefix) else { return false }
        let rest = body.dropFirst(Self.prefix.count)
        let key = rest.prefix { !$0.isWhitespace }.lowercased()
        let value = rest.dropFirst(key.count).trimmingCharacters(in: .whitespaces)

        switch key {
        case "title": title = title ?? Self.nonEmpty(value)
        case "description": description = description ?? Self.nonEmpty(value)
        case "needsconfirmation": needsConfirmation = needsConfirmation || ArgumentSpec.isTruthy(value)
        case "currentdirectorypath": workingDirectory = workingDirectory ?? Self.nonEmpty(value)
        default:
            if key.hasPrefix("argument"), let index = Int(key.dropFirst("argument".count)), let spec = Self.argument(from: value, index: index) {
                arguments.append((index, spec))
            }
        }
        return true
    }

    func fill(_ metadata: inout ScriptMetadata) {
        metadata.name = metadata.name ?? title
        metadata.description = metadata.description ?? description
        metadata.workingDirectory = metadata.workingDirectory ?? workingDirectory
        if needsConfirmation { metadata.confirmation = metadata.confirmation ?? "Run \(metadata.name ?? "this script")?" }
        if metadata.arguments.isEmpty {
            var seen: Set<String> = []
            metadata.arguments = arguments.sorted { $0.index < $1.index }.map(\.spec).filter { seen.insert($0.name).inserted }
        }
    }

    private static func nonEmpty(_ value: String) -> String? { value.isEmpty ? nil : value }

    /// `{ "type": "dropdown", "placeholder": "Mode", "optional": true, "data": [{ "title": "Today", "value": "today" }] }`
    private static func argument(from json: String, index: Int) -> ArgumentSpec? {
        guard let data = json.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let placeholder = object["placeholder"] as? String
        let name = slug(placeholder) ?? "argument\(index)"
        let isOptional = object["optional"] as? Bool ?? false

        var kind = ArgumentSpec.Kind.text
        switch (object["type"] as? String)?.lowercased() {
        case "password": kind = .secret
        case "dropdown":
            let values = (object["data"] as? [[String: Any]] ?? []).compactMap { $0["value"] as? String }
            if Set(values).count >= 2, Set(values).count == values.count { kind = .choice(values) }
        default: break
        }
        if object["secure"] as? Bool == true { kind = .secret }

        var spec = ArgumentSpec(name: name, kind: kind, isOptional: isOptional, description: placeholder)
        spec.isPercentEncoded = object["percentEncoded"] as? Bool ?? false
        return spec
    }

    private static func slug(_ text: String?) -> String? {
        guard let text else { return nil }
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        let joined = words.joined(separator: "-")
        guard let first = joined.first, first.isLetter else { return nil }
        return joined
    }
}
