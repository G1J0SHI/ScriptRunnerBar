@testable import ScriptRunnerBarCore
import XCTest

final class DroppedFilesTests: XCTestCase {
    private func script(_ header: String = "") -> Script {
        Script(url: URL(fileURLWithPath: "/s/tool.sh"), metadata: ScriptMetadataParser.parse(header))
    }

    private func values(_ line: String?, of script: Script) throws -> [String: String] {
        ArgumentCommandLine.values(from: try XCTUnwrap(line), specs: script.argumentSpecs)
    }

    func testAScriptWithoutAFormGetsEveryPathAfterWhatIsTyped() {
        let plain = script()
        XCTAssertEqual(DroppedFiles.commandLine(for: plain, typed: "-v", paths: ["/tmp/a b.txt", "/tmp/c.txt"]), "-v '/tmp/a b.txt' '/tmp/c.txt'")
        XCTAssertEqual(DroppedFiles.commandLine(for: plain, typed: "", paths: ["/tmp/c.txt"]), "'/tmp/c.txt'")
    }

    func testAFormsFileFieldGetsTheFirstPathAndKeepsTheOtherValues() throws {
        let form = script("""
        # @arg mode: fast|slow = slow -- How
        # @arg input: file -- What to read
        """)
        let parsed = try values(DroppedFiles.commandLine(for: form, typed: "fast", paths: ["/tmp/in put.csv", "/tmp/ignored.csv"]), of: form)
        XCTAssertEqual(parsed["input"], "/tmp/in put.csv")
        XCTAssertEqual(parsed["mode"], "fast")
    }

    func testAFormWithoutAPathFieldUsesItsTextFieldOrRefuses() throws {
        let text = script("# @arg name: text -- Who")
        XCTAssertEqual(try values(DroppedFiles.commandLine(for: text, typed: "", paths: ["/tmp/x"]), of: text)["name"], "/tmp/x")
        XCTAssertNil(DroppedFiles.commandLine(for: script("# @arg loud: flag -- Shout"), typed: "", paths: ["/tmp/x"]))
    }
}
