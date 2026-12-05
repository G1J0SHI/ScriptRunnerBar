import Foundation
import ScriptRunnerBarCore

/// Plain-text and JSON views of scripts and history. Pure, so tests check them without running a command.
enum Render {
    private struct ArgumentSummary: Encodable {
        let name: String
        let type: String
        let choices: [String]?
        let defaultValue: String?
        let required: Bool
        let description: String?
    }

    private struct ScriptSummary: Encodable {
        let name: String
        let file: String
        let path: String
        let source: String
        let group: String?
        let description: String?
        let favorite: Bool
        let arguments: [ArgumentSummary]
    }

    private struct RecordSummary: Encodable {
        let script: String
        let outcome: String
        let exitCode: Int32?
        let durationSeconds: Double
        let finishedAt: String
    }

    static func kindName(_ kind: ArgumentSpec.Kind) -> String {
        switch kind {
        case .text: "text"
        case .choice: "choice"
        case .number: "number"
        case .flag: "flag"
        case .file: "file"
        case .folder: "folder"
        case .repo: "repo"
        case .secret: "secret"
        }
    }

    static func scriptsJSON(_ scripts: [Script], favorites: Set<String>) -> String {
        json(scripts.map { script in
            ScriptSummary(
                name: script.displayName, file: script.filename, path: script.id,
                source: script.isBuiltIn ? "built-in" : script.isRequest ? "request" : "mine",
                group: script.group, description: script.subtitle, favorite: favorites.contains(script.id),
                arguments: script.argumentSpecs.map { spec in
                    var choices: [String]?
                    if case .choice(let options) = spec.kind { choices = options }
                    return ArgumentSummary(
                        name: spec.name, type: kindName(spec.kind), choices: choices, defaultValue: spec.defaultValue,
                        required: !spec.isOptional && spec.defaultValue == nil && spec.kind != .flag, description: spec.description
                    )
                }
            )
        })
    }

    static func scriptsTable(_ scripts: [Script], favorites: Set<String>, history: RunHistory, now: Date = Date()) -> String {
        guard !scripts.isEmpty else { return "No scripts." }
        let rows = scripts.map { script -> [String] in
            let last = history.lastRecord(for: script.id).map { "\(mark($0.outcome)) \(relative($0.finishedAt, now: now))" } ?? ""
            return [(favorites.contains(script.id) ? "\u{2605} " : "") + script.displayName, script.filename,
                    script.isBuiltIn ? "built-in" : script.group ?? "", last]
        }
        return table(header: ["NAME", "FILE", "WHERE", "LAST RUN"], rows: rows)
    }

    static func historyTable(_ records: [RunRecord], scripts: [Script], now: Date = Date()) -> String {
        guard !records.isEmpty else { return "No runs yet." }
        let rows = records.map { record in
            [relative(record.finishedAt, now: now), name(of: record, in: scripts), "\(mark(record.outcome)) \(record.outcome.statusDescription)",
             RunDuration.string(from: record.duration)]
        }
        return table(header: ["WHEN", "SCRIPT", "RESULT", "TOOK"], rows: rows)
    }

    static func historyJSON(_ records: [RunRecord], scripts: [Script]) -> String {
        let formatter = ISO8601DateFormatter()
        return json(records.map { record in
            var code: Int32?
            if case .failure(let exitCode) = record.outcome { code = exitCode }
            return RecordSummary(
                script: name(of: record, in: scripts), outcome: outcomeName(record.outcome), exitCode: code,
                durationSeconds: record.duration, finishedAt: formatter.string(from: record.finishedAt)
            )
        })
    }

    static func relative(_ date: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        switch seconds {
        case ..<60: return "just now"
        case ..<3600: return "\(seconds / 60)m ago"
        case ..<86400: return "\(seconds / 3600)h ago"
        default: return "\(seconds / 86400)d ago"
        }
    }

    static func mark(_ outcome: RunOutcome) -> String {
        switch outcome {
        case .success: "\u{2713}"
        case .failure: "\u{2717}"
        case .killed: "\u{25A0}"
        }
    }

    private static func outcomeName(_ outcome: RunOutcome) -> String {
        switch outcome {
        case .success: "success"
        case .failure: "failure"
        case .killed: "stopped"
        }
    }

    private static func name(of record: RunRecord, in scripts: [Script]) -> String {
        scripts.first { $0.id == record.scriptID }?.displayName ?? (record.scriptID as NSString).lastPathComponent
    }

    /// Columns padded to the widest cell; the last one is left ragged.
    static func table(header: [String], rows: [[String]]) -> String {
        let all = [header] + rows
        let widths = header.indices.map { column in all.map { $0[column].count }.max() ?? 0 }
        return all.map { row in
            row.indices.map { column in
                column == row.count - 1 ? row[column] : row[column].padding(toLength: widths[column] + 2, withPad: " ", startingAt: 0)
            }.joined().trimmingCharacters(in: .whitespaces)
        }.joined(separator: "\n")
    }

    static func json(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }
}
