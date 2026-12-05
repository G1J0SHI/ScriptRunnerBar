import Foundation

/// What the app and `srb` both check before starting a script, so the two never disagree.
public enum Preflight {
    /// A reason this script shouldn't start yet, in words: a tool it needs isn't installed.
    public static func problem(for script: Script, findTool: (String) -> String? = { ToolLookup.executable(named: $0) }) -> String? {
        let missingTools = DependencyCheck.missing(for: script, find: findTool)
        return missingTools.isEmpty ? nil : DependencyCheck.message(missing: missingTools, script: script)
    }
}
