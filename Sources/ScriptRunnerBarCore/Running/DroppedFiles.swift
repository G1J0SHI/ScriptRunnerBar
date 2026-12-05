import Foundation

/// Files dropped on a script, or sent from Finder's Services menu, as the command line it runs with.
public enum DroppedFiles {
    /// A form's first file, folder or repo field (else its first text field) gets the first path; a script without a form
    /// gets every path after what's typed. nil when the form has nowhere to put a path.
    public static func commandLine(for script: Script, typed: String, paths: [String]) -> String? {
        guard !paths.isEmpty else { return typed }
        let specs = script.argumentSpecs
        guard !specs.isEmpty else {
            return ([typed] + paths.map(ShellCommand.quote)).filter { !$0.isEmpty }.joined(separator: " ")
        }
        guard let field = specs.first(where: takesPath) ?? specs.first(where: { $0.kind == .text }) else { return nil }
        var values = ArgumentCommandLine.values(from: typed, specs: specs)
        values[field.name] = paths[0]
        return try? ArgumentCommandLine.build(for: specs, values: values, lenient: true)
    }

    private static func takesPath(_ spec: ArgumentSpec) -> Bool {
        switch spec.kind {
        case .file, .folder, .repo: true
        default: false
        }
    }
}
