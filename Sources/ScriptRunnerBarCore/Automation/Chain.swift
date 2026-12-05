import Foundation

/// Scripts run in order, stopping at the first failure unless told to carry on: Build, Test, Lint.
public struct Chain: Codable, Equatable, Identifiable, Sendable {
    public struct Step: Codable, Equatable, Sendable {
        public var script: String
        public var arguments: String

        public init(script: String, arguments: String = "") {
            self.script = script
            self.arguments = arguments
        }
    }

    public var name: String
    public var steps: [Step]
    public var continueOnFailure: Bool
    public var id: String { name }

    public init(name: String, steps: [Step], continueOnFailure: Bool = false) {
        self.name = name
        self.steps = steps
        self.continueOnFailure = continueOnFailure
    }

    enum CodingKeys: String, CodingKey {
        case name, steps, continueOnFailure
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        steps = try container.decode([Step].self, forKey: .steps)
        continueOnFailure = try container.decodeIfPresent(Bool.self, forKey: .continueOnFailure) ?? false
    }
}

public struct ChainResult: Equatable, Sendable {
    public var outcomes: [RunOutcome]
    public var stoppedAt: Int?
    public var skipped: Int

    public var succeeded: Bool { outcomes.allSatisfy { $0 == .success } && stoppedAt == nil }
}

public enum ChainRunner {
    /// Runs each step with `execute`; the chain stops at the first non-success unless it continues on failure.
    public static func run(
        _ chain: Chain, isolation: isolated (any Actor)? = #isolation, execute: (Int, Chain.Step) async -> RunOutcome
    ) async -> ChainResult {
        var result = ChainResult(outcomes: [], stoppedAt: nil, skipped: 0)
        for (index, step) in chain.steps.enumerated() {
            let outcome = await execute(index, step)
            guard !record(outcome, at: index, in: chain, to: &result) else { break }
        }
        return result
    }

    /// The same, for a caller that waits for each step (the command line).
    public static func run(_ chain: Chain, execute: (Int, Chain.Step) -> RunOutcome) -> ChainResult {
        var result = ChainResult(outcomes: [], stoppedAt: nil, skipped: 0)
        for (index, step) in chain.steps.enumerated() {
            guard !record(execute(index, step), at: index, in: chain, to: &result) else { break }
        }
        return result
    }

    /// The one place that decides when a chain stops. True means stop here.
    private static func record(_ outcome: RunOutcome, at index: Int, in chain: Chain, to result: inout ChainResult) -> Bool {
        result.outcomes.append(outcome)
        guard outcome != .success, !chain.continueOnFailure else { return false }
        result.stoppedAt = index
        result.skipped = chain.steps.count - index - 1
        return true
    }
}

/// Chains live in a JSON file you can edit by hand, so the app and `srb chain` share them.
public struct ChainLibrary {
    public let url: URL

    public init(url: URL = Self.standardURL) {
        self.url = url
    }

    public static var standardURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("ScriptRunnerBar/chains.json")
    }

    /// Empty when the file doesn't exist; an error that says what's wrong when it isn't valid.
    public func load() throws -> [Chain] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        do {
            return try JSONDecoder().decode([Chain].self, from: data)
        } catch {
            throw ChainError.unreadable(url.path, error.localizedDescription)
        }
    }

    public func save(_ chains: [Chain]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(chains).write(to: url, options: .atomic)
    }

    public func chain(named name: String) throws -> Chain {
        let chains = try load()
        let wanted = name.lowercased()
        guard let found = chains.first(where: { $0.name.lowercased() == wanted }) else {
            throw ChainError.unknown(name, chains.map(\.name))
        }
        return found
    }
}

public enum ChainError: LocalizedError, Equatable {
    case unreadable(String, String)
    case unknown(String, [String])

    public var errorDescription: String? {
        switch self {
        case .unreadable(let path, let reason): "Couldn\u{2019}t read \(path): \(reason)"
        case .unknown(let name, let known):
            known.isEmpty ? "There are no chains yet. Add some to the chains file." : "No chain called \u{201C}\(name)\u{201D}. Known: \(known.joined(separator: ", "))."
        }
    }
}
