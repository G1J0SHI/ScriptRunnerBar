import Foundation

public struct RunLog: Identifiable, Equatable, Sendable {
    public var id: String { url.lastPathComponent }
    public var uniqueID: String { "\(scriptPath)#\(id)" }
    public let scriptPath: String
    public let date: Date
    public let outcome: RunOutcome
    public let duration: TimeInterval
    public let arguments: String
    public let input: String?
    public let inputSource: String?
    public let url: URL

    /// Every word of `query` appears (ignoring case) in the script's name, the arguments, the input or the outcome.
    public func matches(_ query: String, scriptName: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let haystack = [scriptName, arguments, input ?? "", outcome.statusDescription].joined(separator: " ")
        return words.allSatisfy { haystack.range(of: String($0), options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

/// The input and output of finished runs, kept so they can be read, searched and compared after the tab is closed.
/// What is saved is what went in and what the script printed, readable by you alone. Bounded per script.
public final class RunLogStore {
    public static let defaultKeep = 20
    private static let maxBytes = 1_000_000
    private static let maxInputBytes = 100_000

    /// Saved in place of the arguments of a script that takes a secret, so the secret never reaches the disk.
    public static let hiddenArguments = "(hidden: this script takes a secret)"

    private struct Stored: Codable {
        let scriptPath: String
        let date: Date
        let outcome: RunOutcome
        let duration: TimeInterval
        let output: String
        let arguments: String?
        let input: String?
        let inputSource: String?
    }

    private let root: URL
    private let keep: Int
    private let now: () -> Date
    private let manager = FileManager.default

    public init(root: URL, keep: Int = defaultKeep, now: @escaping () -> Date = Date.init) {
        self.root = root
        self.keep = max(1, keep)
        self.now = now
    }

    public static var standard: RunLogStore {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return RunLogStore(root: support.appendingPathComponent("ScriptRunnerBar/Logs", isDirectory: true))
    }

    @discardableResult
    public func save(
        output: String, scriptPath: String, outcome: RunOutcome, duration: TimeInterval,
        arguments: String = "", input: String? = nil, inputSource: String? = nil
    ) throws -> RunLog {
        var text = output
        if text.utf8.count > Self.maxBytes {
            text = "[earlier output omitted]\n" + String(decoding: Array(text.utf8.suffix(Self.maxBytes)), as: UTF8.self)
        }
        let input = input.map { String(decoding: Array($0.utf8.prefix(Self.maxInputBytes)), as: UTF8.self) }
        let date = now()
        let folder = folder(for: scriptPath)
        try PrivateStorage.createDirectory(folder)
        var stamp = Int(date.timeIntervalSince1970 * 1000)
        while manager.fileExists(atPath: folder.appendingPathComponent("\(stamp).json").path) { stamp += 1 }
        let url = folder.appendingPathComponent("\(stamp).json")
        let stored = Stored(
            scriptPath: scriptPath, date: Date(timeIntervalSince1970: Double(stamp) / 1000), outcome: outcome, duration: duration,
            output: text, arguments: arguments, input: input, inputSource: inputSource
        )
        try PrivateStorage.write(JSONEncoder().encode(stored), to: url)
        prune(scriptPath)
        return log(from: stored, at: url)
    }

    /// Newest first.
    public func logs(for scriptPath: String) -> [RunLog] {
        let urls = (try? manager.contentsOfDirectory(at: folder(for: scriptPath), includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "json" }.compactMap { url in
            read(url).map { log(from: $0, at: url) }
        }.sorted { $0.date > $1.date }
    }

    /// The newest `limit` runs of every script, newest first. File names are millisecond stamps, so only those are opened.
    public func recent(limit: Int) -> [RunLog] {
        let folders = (try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let files = folders.flatMap { (try? manager.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
        let newest = files.filter { $0.pathExtension == "json" }.sorted { Self.stamp($0) > Self.stamp($1) }.prefix(limit)
        return newest.compactMap { url in read(url).map { log(from: $0, at: url) } }.sorted { $0.date > $1.date }
    }

    public func output(of log: RunLog) -> String { read(log.url)?.output ?? "" }

    /// Lines containing `query` (ignoring case) across every saved run of the script, newest run first.
    public func search(_ query: String, scriptPath: String) -> [(log: RunLog, line: Int, text: String)] {
        guard !query.isEmpty else { return [] }
        return logs(for: scriptPath).flatMap { log in
            output(of: log).components(separatedBy: "\n").enumerated().compactMap { index, line in
                line.range(of: query, options: .caseInsensitive) == nil ? nil : (log, index + 1, line)
            }
        }
    }

    /// What changed in this run's output compared with the run before it; nil for the oldest run.
    public func diffAgainstPrevious(_ log: RunLog) -> [DiffLine]? {
        let all = logs(for: log.scriptPath)
        // By file name: the same file can be reached as /var/... or /private/var/..., which makes whole-value equality unreliable.
        guard let index = all.firstIndex(where: { $0.id == log.id }), index + 1 < all.count else { return nil }
        return LineDiff.diff(old: output(of: all[index + 1]), new: output(of: log))
    }

    public func forget(_ scriptPath: String) {
        try? manager.removeItem(at: folder(for: scriptPath))
    }

    public func remove(_ log: RunLog) {
        try? manager.removeItem(at: log.url)
    }

    public func forgetAll() {
        for folder in (try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            try? manager.removeItem(at: folder)
        }
    }

    func folder(for scriptPath: String) -> URL {
        let digest = scriptPath.utf8.reduce(into: UInt64(14_695_981_039_346_656_037)) { hash, byte in
            hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return root.appendingPathComponent(String(digest, radix: 16), isDirectory: true)
    }

    private static func stamp(_ url: URL) -> Int {
        Int(url.deletingPathExtension().lastPathComponent) ?? 0
    }

    private func log(from stored: Stored, at url: URL) -> RunLog {
        RunLog(
            scriptPath: stored.scriptPath, date: stored.date, outcome: stored.outcome, duration: stored.duration,
            arguments: stored.arguments ?? "", input: stored.input, inputSource: stored.inputSource, url: url
        )
    }

    private func read(_ url: URL) -> Stored? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
    }

    private func prune(_ scriptPath: String) {
        for old in logs(for: scriptPath).dropFirst(keep) { try? manager.removeItem(at: old.url) }
    }
}
