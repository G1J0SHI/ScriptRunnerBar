import AppKit
import ScriptRunnerBarCore

/// The Services menu in Finder and other apps: hands the selected files or text to a script picked in Quick Run.
@MainActor
final class ServicesProvider: NSObject {
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
    }

    @objc func runScriptWithFiles(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else {
            error.pointee = "Select a file or folder first."
            return
        }
        send(.files(urls))
    }

    @objc func sendTextToScript(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let text = pasteboard.string(forType: .string), !text.isEmpty else {
            error.pointee = "Select some text first."
            return
        }
        send(.text(PipedOutput(text: text, source: "Services")))
    }

    private func send(_ input: ScriptInput) {
        model.inputToSend = input
        model.summonQuickRun()
    }
}
