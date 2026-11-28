import ScriptRunnerBarCore
import SwiftUI

/// New or edit a saved request: paste (or import) a curl command, see what it
/// will send, then save it, or save and send it in one go.
struct RequestSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: RequestDraft
    @State private var isImporting = false
    @State private var importError: String?
    @FocusState private var commandIsFocused: Bool

    init(draft: RequestDraft) {
        _draft = State(initialValue: draft)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(draft.requestID == nil ? "New Request" : "Edit Request")
                .font(.headline)

            TextField("Name", text: $draft.name, prompt: Text(draft.suggestedName))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Request name")

            commandEditor
            RequestPreview(parsed: draft.parsed, isEmpty: draft.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            PlaceholderStatus(command: draft.command, environment: model.activeEnvironment)

            Text("Sent with your Mac\u{2019}s curl. Variables like $TOKEN are sent as written, and pipes or redirects aren\u{2019}t run.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { model.saveRequest(draft, andRun: false) }
                    .disabled(draft.savedRequest == nil)
                Button("Save and Send") { model.saveRequest(draft, andRun: true) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.savedRequest == nil)
                    .help("Save and Send (\u{2318}\u{21A9})")
            }
        }
        .padding(20)
        .frame(width: 580)
        .onAppear { commandIsFocused = true }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.plainText, .shellScript, .text, .data]) { result in
            importCommand(from: result)
        }
        .fileDialogMessage("Choose a file containing a curl command")
        .alert("Couldn\u{2019}t import the file", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
    }

    private var commandEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("cURL command")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button("Paste") {
                    if let text = SystemActions.clipboardText() { draft.command = text }
                }
                .controlSize(.small)
                .help("Replace the command with the clipboard\u{2019}s contents")
                Button("Import File\u{2026}") { isImporting = true }
                    .controlSize(.small)
                    .help("Use a curl command saved in a .sh, .curl or .txt file")
            }
            TextEditor(text: $draft.command)
                .font(.system(.callout, design: .monospaced))
                .autocorrectionDisabled()
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(minHeight: 150, maxHeight: 260)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
                .focused($commandIsFocused)
                .accessibilityLabel("cURL command")
                .overlay(alignment: .topLeading) {
                    if draft.command.isEmpty {
                        Text("curl https://api.example.com/items -H 'Accept: application/json'")
                            .font(.system(.callout, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
        }
    }

    private func importCommand(from result: Result<URL, Error>) {
        do {
            try draft.importCommand(from: result.get())
        } catch {
            importError = error.localizedDescription
        }
    }
}

/// What the command will send, or why it can't be sent, under the editor.
private struct RequestPreview: View {
    let parsed: Result<CurlCommand, CurlCommand.ParseError>
    let isEmpty: Bool

    var body: some View {
        Group {
            if isEmpty {
                Label("Paste a command copied with \u{201C}Copy as cURL\u{201D} from a browser\u{2019}s developer tools, Postman or API docs.",
                      systemImage: "doc.on.clipboard")
                    .foregroundStyle(.secondary)
            } else {
                switch parsed {
                case let .success(curl): summary(of: curl)
                case let .failure(error):
                    Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)
    }

    private func summary(of curl: CurlCommand) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                MethodBadge(method: curl.method)
                Text(curl.url)
                    .font(.system(.callout, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Text(details(of: curl))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .accessibilityElement(children: .combine)
    }

    private func details(of curl: CurlCommand) -> String {
        var parts: [String] = []
        let names = curl.headers.map(\.name)
        parts.append(names.isEmpty ? "No headers" : "\(names.count) header\(names.count == 1 ? "" : "s"): \(names.joined(separator: ", "))")
        if let body = curl.body {
            parts.append("body \(ByteCountFormatter.string(fromByteCount: Int64(body.utf8.count), countStyle: .file))")
        }
        return parts.joined(separator: " \u{00B7} ")
    }
}

/// Where each `{{placeholder}}` gets its value when the request is sent.
private struct PlaceholderStatus: View {
    let command: String
    let environment: RequestEnvironment?

    var body: some View {
        let references = Placeholders.references(in: command)
        if !references.isEmpty {
            let values = environment?.values ?? [:]
            let defaults = Dictionary(references.compactMap { reference in reference.fallback.map { (reference.name, $0) } },
                                      uniquingKeysWith: { first, _ in first })
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Placeholders.names(in: command), id: \.self) { name in
                    source(of: name, values: values, fallback: defaults[name])
                }
                Text("Type values in the row\u{2019}s Arguments field, such as \u{201C}42 id=7\u{201D}. Quote a default that has a | in it.")
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func source(of name: String, values: [String: String], fallback: String?) -> some View {
        let description: String
        let isReady: Bool
        if let position = Int(name), position > 0 {
            description = "word \(position) in Arguments"
            isReady = fallback != nil
        } else if values[name] != nil, let environment {
            description = "\u{201C}\(environment.name)\u{201D}, or \(name)=\u{2026} in Arguments"
            isReady = true
        } else {
            description = "\(name)=\u{2026} in Arguments" + (fallback.map { ", else \u{201C}\($0)\u{201D}" } ?? "")
            isReady = fallback != nil
        }
        return Label {
            Text("{{\(name)}} comes from \(description)").foregroundStyle(.secondary)
        } icon: {
            // Colour only on the icon: small coloured text fails contrast.
            Image(systemName: isReady ? "checkmark.circle.fill" : "text.cursor")
                .foregroundStyle(isReady ? Color.green : Color.orange)
        }
    }
}

/// HTTP methods in the colours most API tools use, so they read at a glance.
private func methodColor(_ method: String) -> Color {
    switch method {
    case "GET", "HEAD": .green
    case "POST": .orange
    case "PUT", "PATCH": .blue
    case "DELETE": .red
    default: .purple
    }
}

/// "POST" in a tinted capsule.
struct MethodBadge: View {
    let method: String

    var body: some View {
        Badge(method, tint: methodColor(method))
            .accessibilityLabel("\(method) request")
    }
}

/// The row icon for a saved request: its method on a tinted tile, like a
/// built-in's category tile.
struct RequestIcon: View {
    /// nil when the command doesn't parse.
    let method: String?
    var size: CGFloat = 28

    var body: some View {
        let tint = method.map(methodColor) ?? .secondary
        Group {
            if let method {
                Text(method.count > 4 ? String(method.prefix(3)) : method)
                    .font(.system(size: size * 0.3, weight: .bold, design: .rounded))
            } else {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: size * 0.45, weight: .semibold))
            }
        }
        .foregroundStyle(tint)
        .frame(width: size, height: size)
        .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: size * 0.25))
        .accessibilityLabel(method.map { "\($0) request" } ?? "Request that needs fixing")
    }
}
