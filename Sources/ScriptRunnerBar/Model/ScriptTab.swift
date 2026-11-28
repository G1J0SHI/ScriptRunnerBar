import ScriptRunnerBarCore

/// The script list's tabs: the user's files, the built-ins, saved curl requests.
enum ScriptTab: CaseIterable, Identifiable {
    case mine, builtIn, requests

    var id: Self { self }

    var title: String {
        switch self {
        case .mine: "My Scripts"
        case .builtIn: "Built-in"
        case .requests: "Requests"
        }
    }

    func contains(_ script: Script) -> Bool {
        switch self {
        case .mine: script.isUserFile
        case .builtIn: script.isBuiltIn
        case .requests: script.isRequest
        }
    }
}
