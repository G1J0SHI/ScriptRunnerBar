import Foundation

/// What `tools/call` hands to the host to run: the host starts the process, so Core stays free of terminals and pipes.
public struct MCPRunResult: Sendable {
    public var exitCode: Int32
    public var output: String
    public var errors: String
    public var duration: TimeInterval

    public init(exitCode: Int32, output: String, errors: String, duration: TimeInterval) {
        self.exitCode = exitCode
        self.output = output
        self.errors = errors
        self.duration = duration
    }
}

/// A Model Context Protocol server for scripts, one JSON-RPC message per line over stdio.
/// A plain function from a request line to a response line; never runs a script that asks for confirmation.
public final class MCPServer {
    public static let supportedVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]
    private static let maxOutputBytes = 100_000

    private let scripts: () -> [Script]
    private let run: (Script, String) -> MCPRunResult
    private let name: String
    private let version: String

    public init(name: String = "srb", version: String, scripts: @escaping () -> [Script], run: @escaping (Script, String) -> MCPRunResult) {
        self.name = name
        self.version = version
        self.scripts = scripts
        self.run = run
    }

    /// The scripts offered, with the tool name each is known by (letters, digits, `_` and `-`; unique).
    public func tools() -> [(name: String, script: Script)] {
        var used = Set<String>(), result: [(String, Script)] = []
        for script in scripts().sorted(by: { ($0.filename.lowercased(), $0.id) < ($1.filename.lowercased(), $1.id) }) {
            let base = Self.toolName(for: script)
            var candidate = base, counter = 2
            while !used.insert(candidate).inserted {
                candidate = "\(base)_\(counter)"
                counter += 1
            }
            result.append((candidate, script))
        }
        return result
    }

    static func toolName(for script: Script) -> String {
        let bare = (script.filename as NSString).deletingPathExtension.lowercased()
        let cleaned = String(bare.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") ? $0 : "_" }).prefix(64)
        return cleaned.isEmpty ? "script" : String(cleaned)
    }

    // MARK: - Messages

    /// The response for one request line, or nil when there is nothing to send back (a notification).
    public func handle(line: String) -> String? {
        guard let data = line.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) else {
            return Self.encode(error: -32700, message: "Parse error", id: NSNull())
        }
        guard let request = object as? [String: Any], request["jsonrpc"] as? String == "2.0", let method = request["method"] as? String else {
            return Self.encode(error: -32600, message: "Invalid request", id: (object as? [String: Any])?["id"] ?? NSNull())
        }
        let id = request["id"]
        let params = request["params"] as? [String: Any] ?? [:]
        // A request without an id is a notification, which is never answered.
        guard let id else { return nil }

        switch method {
        case "initialize": return Self.encode(result: initialize(params), id: id)
        case "ping": return Self.encode(result: [:], id: id)
        case "tools/list": return Self.encode(result: ["tools": tools().map { Self.describe($0.name, $0.script) }], id: id)
        case "tools/call": return call(params, id: id)
        default: return Self.encode(error: -32601, message: "Method not found: \(method)", id: id)
        }
    }

    private func initialize(_ params: [String: Any]) -> [String: Any] {
        let asked = params["protocolVersion"] as? String ?? ""
        return [
            "protocolVersion": Self.supportedVersions.contains(asked) ? asked : Self.supportedVersions[0],
            "capabilities": ["tools": ["listChanged": false]],
            "serverInfo": ["name": name, "version": version],
        ]
    }

    // MARK: - Tools

    static func describe(_ toolName: String, _ script: Script) -> [String: Any] {
        var properties: [String: Any] = [:], required: [String] = []
        let specs = script.argumentSpecs.filter { $0.kind != .secret }
        for spec in specs {
            var property: [String: Any] = [:]
            switch spec.kind {
            case .choice(let options): property = ["type": "string", "enum": options]
            case .number: property = ["type": "number"]
            case .flag: property = ["type": "boolean"]
            default: property = ["type": "string"]
            }
            if let text = spec.description { property["description"] = text }
            if let value = spec.defaultValue { property["default"] = value }
            properties[spec.name] = property
            if spec.isRequired { required.append(spec.name) }
        }
        if script.argumentSpecs.isEmpty {
            properties["arguments"] = ["type": "array", "items": ["type": "string"], "description": "Arguments for the script, one word each."]
        }
        var schema: [String: Any] = ["type": "object", "properties": properties]
        if !required.isEmpty { schema["required"] = required }
        var description = script.subtitle.map { "\(script.displayName): \($0)" } ?? script.displayName
        if script.confirmationPrompt != nil { description += " (asks for confirmation, so it can\u{2019}t be run from here)" }
        return ["name": toolName, "description": description, "inputSchema": schema]
    }

    private func call(_ params: [String: Any], id: Any) -> String {
        guard let toolName = params["name"] as? String else { return Self.encode(error: -32602, message: "Missing tool name", id: id) }
        guard let script = tools().first(where: { $0.name == toolName })?.script else {
            return Self.encode(error: -32602, message: "Unknown tool: \(toolName)", id: id)
        }
        if let prompt = script.confirmationPrompt {
            return Self.encode(result: Self.text("\u{201C}\(script.displayName)\u{201D} asks for confirmation (\(prompt)), so it has to be run in ScriptRunnerBar.", isError: true), id: id)
        }
        let commandLine: String
        do {
            commandLine = try Self.commandLine(for: script, arguments: params["arguments"] as? [String: Any] ?? [:], list: params["arguments"] as? [Any])
        } catch {
            return Self.encode(result: Self.text(error.localizedDescription, isError: true), id: id)
        }

        let result = run(script, commandLine)
        var text = Self.truncated(result.output).replacingOccurrences(of: "\n+$", with: "", options: .regularExpression)
        if !result.errors.isEmpty { text += (text.isEmpty ? "" : "\n") + "[stderr]\n" + Self.truncated(result.errors) }
        text += (text.isEmpty ? "" : "\n") + "[exit \(result.exitCode), \(RunDuration.string(from: result.duration))]"
        return Self.encode(result: Self.text(text, isError: result.exitCode != 0), id: id)
    }

    /// Typed arguments are checked like everywhere else; a plain script takes a list of words. A secret can't be passed.
    static func commandLine(for script: Script, arguments: [String: Any], list: [Any]?) throws -> String {
        let specs = script.argumentSpecs
        if specs.isEmpty {
            let words = ((arguments["arguments"] as? [Any]) ?? list ?? []).map { "\($0)" }
            return try LinkArguments.commandLine(forWords: words, script: script)
        }
        var values: [String: String] = [:]
        for (key, value) in arguments {
            guard let spec = specs.first(where: { $0.name == key }) else { throw LinkError.unknownArgument(key) }
            guard spec.kind != .secret else { throw LinkError.invalidArguments("Secrets can\u{2019}t be passed through an assistant.") }
            switch value {
            case let flag as Bool: values[key] = flag ? "true" : ""
            case let number as NSNumber: values[key] = number.stringValue
            case let string as String: values[key] = string
            default: throw LinkError.invalidArguments("\u{201C}\(key)\u{201D} must be text, a number or true/false.")
            }
        }
        do {
            return try ArgumentCommandLine.build(for: specs, values: values)
        } catch {
            throw LinkError.invalidArguments(error.localizedDescription)
        }
    }

    // MARK: - JSON

    private static func truncated(_ text: String) -> String {
        guard text.utf8.count > maxOutputBytes else { return text }
        return String(decoding: Array(text.utf8.prefix(maxOutputBytes)), as: UTF8.self) + "\n[output cut off]"
    }

    private static func text(_ text: String, isError: Bool) -> [String: Any] {
        ["content": [["type": "text", "text": text]], "isError": isError]
    }

    private static func encode(result: [String: Any], id: Any) -> String {
        serialize(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private static func encode(error code: Int, message: String, id: Any) -> String {
        serialize(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]])
    }

    private static func serialize(_ object: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}
