import ScriptRunnerBarCore

enum ScriptTab: String, CaseIterable, Identifiable {
    case mine, builtIn, requests, history

    var id: Self { self }

    /// Where a script lives. History is not one of them: it lists runs, not scripts.
    static let sources: [ScriptTab] = [.mine, .builtIn, .requests]

    var title: String {
        switch self {
        case .mine: "My Scripts"
        case .builtIn: "Built-in"
        case .requests: "Requests"
        case .history: "History"
        }
    }

    var symbol: String {
        switch self {
        case .mine: "terminal"
        case .builtIn: "wrench.and.screwdriver"
        case .requests: "paperplane"
        case .history: "clock.arrow.circlepath"
        }
    }

    func contains(_ script: Script) -> Bool {
        switch self {
        case .mine: script.isUserFile
        case .builtIn: script.isBuiltIn
        case .requests: script.isRequest
        case .history: false
        }
    }
}
