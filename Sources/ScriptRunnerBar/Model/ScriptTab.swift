import ScriptRunnerBarCore

/// The two halves of the script list.
enum ScriptTab: CaseIterable, Identifiable {
    case mine, builtIn

    var id: Self { self }

    var title: String {
        switch self {
        case .mine: "My Scripts"
        case .builtIn: "Built-in"
        }
    }

    func contains(_ script: Script) -> Bool {
        (self == .builtIn) == script.isBuiltIn
    }
}
