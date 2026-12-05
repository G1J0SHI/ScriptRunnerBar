import AppKit
import Foundation
import ScriptRunnerBarCore

/// Export and import of a script bundle, with the same checks as `srb export` and `srb import`.
extension AppModel {
    func exportScripts() {
        do {
            let export = try ScriptBundle.export(from: scriptsDirectory)
            guard !export.bundle.files.isEmpty else {
                alert = AlertContent(title: "Nothing to export", message: "There are no files in \(scriptsDirectory.path).")
                return
            }
            if !export.warnings.isEmpty {
                let places = export.warnings.prefix(8).map { "\($0.path), line \($0.line)" }.joined(separator: "\n")
                let more = export.warnings.count > 8 ? "\n\u{2026} and \(export.warnings.count - 8) more" : ""
                guard SystemActions.confirm(
                    title: "Some lines look like a password or token",
                    message: "\(places)\(more)\n\nMove them to Settings \u{2192} Environment before sharing. Export anyway?",
                    button: "Export Anyway"
                ) else { return }
            }
            guard let url = SystemActions.chooseSaveURL(name: "ScriptRunnerBar-scripts.srbundle") else { return }
            try export.bundle.encoded().write(to: url, options: .atomic)
            alert = AlertContent(title: "Exported \(export.bundle.files.count) files", message: url.path)
        } catch {
            alert = AlertContent(couldnt: "export scripts", error: error)
        }
    }

    func importScripts() {
        guard let url = SystemActions.chooseOpenURL(message: "Choose a ScriptRunnerBar bundle (.srbundle)") else { return }
        do {
            let bundle = try ScriptBundle.decode(Data(contentsOf: url))
            let plan = try bundle.install(into: scriptsDirectory, dryRun: true)
            guard !plan.added.isEmpty else {
                alert = AlertContent(title: "Nothing new to add", message: "\(plan.unchanged.count) files are already here and \(plan.skipped.count) differ from yours.")
                return
            }
            guard SystemActions.confirm(
                title: "Add \(plan.added.count) files?",
                message: "They go into \(scriptsDirectory.path). \(plan.skipped.count) of your files that differ will be kept as they are.",
                button: "Add"
            ) else { return }
            let report = try bundle.install(into: scriptsDirectory)
            reloadScripts()
            alert = AlertContent(title: "Added \(report.added.count) files", message: "Review new scripts before running them.")
        } catch {
            alert = AlertContent(couldnt: "import scripts", error: error)
        }
    }
}
