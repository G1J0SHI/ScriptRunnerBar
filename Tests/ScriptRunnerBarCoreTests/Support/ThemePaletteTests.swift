import XCTest

/// The 60-30-10 palette lives in Theme.swift. A raw `.red` or `.yellow` anywhere else would quietly add a fourth colour.
final class ThemePaletteTests: XCTestCase {
    private let colours = "red|green|orange|yellow|blue|purple|pink|teal|mint|indigo|cyan|brown|accentColor"

    private var appSources: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/ScriptRunnerBar")
    }

    private func swiftFiles() throws -> [URL] {
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: appSources, includingPropertiesForKeys: nil))
        return enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    }

    func testNoColourIsNamedOutsideTheTheme() throws {
        let raw = try NSRegularExpression(pattern: #"(?<![A-Za-z0-9_])\.(\#(colours))(?![A-Za-z0-9_])|Color\.(\#(colours))(?![A-Za-z0-9_])|NSColor\.system[A-Z]\w*"#)
        var offenders: [String] = []
        let files = try swiftFiles()
        XCTAssertGreaterThan(files.count, 40, "the app's sources were found")
        for file in files where file.lastPathComponent != "Theme.swift" {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (number, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                if raw.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                    offenders.append("\(file.lastPathComponent):\(number + 1)")
                }
            }
        }
        XCTAssertEqual(offenders, [], "use Theme.primary, .secondary, .sparkle, or a status colour")
    }

    func testTheThemeHasExactlyThreeRolesAndThreeStatusColours() throws {
        let theme = try String(contentsOf: appSources.appendingPathComponent("Views/Theme.swift"), encoding: .utf8)
        let declared = theme.components(separatedBy: "\n").filter { $0.hasPrefix("    static let ") && $0.contains("Color") }
        XCTAssertEqual(declared.count, 6, "primary, secondary, sparkle, success, failure, warning")
    }
}
