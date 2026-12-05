import Foundation

/// Where an assistant should find `srb`, and the MCP settings that point it there.
public enum MCPSetup {
    public static let serverName = "scriptrunnerbar"

    /// The install script's link or Homebrew's survive updates, so they win over the copy inside the app.
    /// Assistants launched from the Dock often lack your shell's PATH, so the path is always absolute.
    public static func commandPath(
        bundled: String,
        home: String = NSHomeDirectory(),
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> String {
        let links = ["\(home)/.local/bin/srb", "/opt/homebrew/bin/srb", "/usr/local/bin/srb"]
        return links.first(where: isExecutable) ?? bundled
    }

    /// The `mcpServers` block Claude, Cursor, VS Code and most other assistants read.
    public static func configJSON(command: String) -> String {
        let config = ["mcpServers": [serverName: ["command": command, "args": ["mcp"]]]]
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? JSONSerialization.data(withJSONObject: config, options: options) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
