import Foundation
import ScriptRunnerBarCore

enum ExportBundle: Command {
    static let spec = CommandSpec(
        name: "export",
        abstract: "Pack your scripts (and the helper files they source) into one file to share.",
        discussion: """
        Refuses when a script looks like it has a password or token written into it; move those to
        Settings \u{2192} Environment, or pass --allow-secrets if you are sure.

          srb export                      everything, to ScriptRunnerBar-scripts.srbundle
          srb export -o team.srbundle Git Work   only the Git and Work folders
          srb import team.srbundle        on the other Mac
        """,
        options: [
            .scriptsDirectory,
            .option("output", short: "o", value: "file", help: "Where to write it. Use - for standard output."),
            .flag("allow-secrets", help: "Export even if something looks like a hard-coded secret."),
        ],
        positionals: [PositionalSpec(name: "folders", help: "Only these folders inside your scripts folder.", isRequired: false, isVariadic: true)]
    )

    static func run(_ input: ParsedInput) throws {
        let context = CLIContext(input)
        let output = input.string("output") ?? "ScriptRunnerBar-scripts.srbundle"
        let (folders, allowSecrets) = (input.list("folders"), input.flag("allow-secrets"))
        let export = try ScriptBundle.export(from: context.scriptsDirectory, onlyUnder: folders)
        for skipped in export.skipped { Terminal.printError("skipped \(skipped)") }

        if !export.warnings.isEmpty, !allowSecrets {
            let places = export.warnings.map { "\($0.path):\($0.line)" }.joined(separator: "\n  ")
            throw CLIError("These lines look like a hard-coded password or token, so nothing was exported:\n  \(places)\n"
                + "Move the value to Settings \u{2192} Environment, or run again with --allow-secrets.")
        }
        guard !export.bundle.files.isEmpty else { throw CLIError("There is nothing to export in \(context.scriptsDirectory.path).") }

        let data = try export.bundle.encoded()
        if output == "-" {
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        } else {
            try data.write(to: URL(fileURLWithPath: (output as NSString).expandingTildeInPath), options: .atomic)
            print("Exported \(export.bundle.files.count) files to \(output).")
        }
    }
}

enum ImportBundle: Command {
    static let spec = CommandSpec(
        name: "import",
        abstract: "Add the scripts in a bundle to your scripts folder.",
        discussion: "Nothing you already have is replaced unless you say --overwrite. Try --dry-run first to see what would happen.",
        options: [
            .scriptsDirectory,
            .flag("overwrite", help: "Replace files that differ, instead of leaving them alone."),
            .flag("dry-run", help: "Say what would change, and change nothing."),
        ],
        positionals: [PositionalSpec(name: "file", help: "The bundle file.", completion: .files)]
    )

    static func run(_ input: ParsedInput) throws {
        let context = CLIContext(input)
        let (file, overwrite, dryRun) = (input.required("file"), input.flag("overwrite"), input.flag("dry-run"))
        let path = (file as NSString).expandingTildeInPath
        guard let data = FileManager.default.contents(atPath: path) else { throw CLIError("Can\u{2019}t read \(file).") }
        let report = try ScriptBundle.decode(data).install(into: context.scriptsDirectory, conflicts: overwrite ? .overwrite : .skip, dryRun: dryRun)

        let verb = dryRun ? "Would " : ""
        print("\(verb)add \(report.added.count), \(verb.isEmpty ? "replaced" : "replace") \(report.replaced.count), "
            + "unchanged \(report.unchanged.count), left alone \(report.skipped.count).")
        for name in report.skipped { print("  kept yours: \(name)  (use --overwrite to replace it)") }
    }
}
