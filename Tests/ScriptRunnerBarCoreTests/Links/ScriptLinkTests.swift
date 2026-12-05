@testable import ScriptRunnerBarCore
import XCTest

final class ScriptLinkTests: XCTestCase {
    private func parse(_ text: String) throws -> ScriptLink {
        try ScriptLink.parse(XCTUnwrap(URL(string: text), "not a URL: \(text)"))
    }

    private func assertRefused(_ text: String, _ expected: LinkError, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try parse(text), text, file: file, line: line) {
            XCTAssertEqual($0 as? LinkError, expected, text, file: file, line: line)
        }
    }

    // MARK: - Reading

    func testARunLinkWithArguments() throws {
        let link = try parse("scriptrunnerbar://run/standup.sh?args=week")
        XCTAssertEqual(link.action, .run)
        XCTAssertEqual(link.target, "standup.sh")
        XCTAssertEqual(link.arguments, "week")
        XCTAssertFalse(link.background)
    }

    func testEveryAction() throws {
        XCTAssertEqual(try parse("scriptrunnerbar://show/a.sh").action, .show)
        XCTAssertEqual(try parse("scriptrunnerbar://edit/a.sh").action, .edit)
        let new = try parse("scriptrunnerbar://new?name=Deploy&lang=zsh")
        XCTAssertEqual(new.action, .new)
        XCTAssertEqual(new.newName, "Deploy")
        XCTAssertEqual(new.language, "zsh")
    }

    func testSchemeAndHostIgnoreCase() throws {
        XCTAssertEqual(try parse("ScriptRunnerBar://RUN/a.sh").action, .run)
    }

    func testNamedArgumentsBackgroundAndID() throws {
        let link = try parse("scriptrunnerbar://run/standup?mode=week&team=core&background=1&id=%2FUsers%2Fme%2Fstandup.sh")
        XCTAssertEqual(link.named, ["mode": "week", "team": "core"])
        XCTAssertTrue(link.background)
        XCTAssertEqual(link.id, "/Users/me/standup.sh")
    }

    func testAnIDAloneNamesTheScript() throws {
        XCTAssertEqual(try parse("scriptrunnerbar://run?id=builtin%3ADev%2Ftodo-finder.sh").id, "builtin:Dev/todo-finder.sh")
    }

    func testPercentTwentyIsASpaceAndPlusIsAPlus() throws {
        XCTAssertEqual(try parse("scriptrunnerbar://run/a.sh?args=a%20b").arguments, "a b")
        XCTAssertEqual(try parse("scriptrunnerbar://run/a.sh?args=a+b").arguments, "a+b")
        XCTAssertEqual(try parse("scriptrunnerbar://run/My%20Script").target, "My Script")
    }

    func testBackgroundOnlyCountsWhenAskedFor() throws {
        XCTAssertFalse(try parse("scriptrunnerbar://run/a?background=0").background)
        XCTAssertTrue(try parse("scriptrunnerbar://run/a?background=true").background)
    }

    // MARK: - Refusing

    func testWrongSchemesAndActions() {
        assertRefused("https://run/a.sh", .malformed)
        assertRefused("scriptrunnerbar://delete/a.sh", .unknownAction("delete"))
        assertRefused("scriptrunnerbar://run-everything/a.sh", .unknownAction("run-everything"))
        assertRefused("scriptrunnerbar:///a.sh", .malformed)
    }

    func testMissingTargets() {
        assertRefused("scriptrunnerbar://run", .missingTarget)
        assertRefused("scriptrunnerbar://run/", .missingTarget)
        assertRefused("scriptrunnerbar://show", .missingTarget)
        assertRefused("scriptrunnerbar://new", .missingTarget)
        assertRefused("scriptrunnerbar://new?name=", .missingTarget)
    }

    func testPathsAreNeverAccepted() {
        let hostile = [
            "scriptrunnerbar://run/..%2F..%2Fetc%2Fpasswd", "scriptrunnerbar://run/a/b", "scriptrunnerbar://run/%2Fetc%2Fpasswd",
            "scriptrunnerbar://run/..", "scriptrunnerbar://run/.", "scriptrunnerbar://run/a%5Cb", "scriptrunnerbar://run/%2E%2E%2Fx",
            "scriptrunnerbar://run//etc/passwd", "scriptrunnerbar://run/~%2F.ssh%2Fid_rsa",
        ]
        for text in hostile {
            XCTAssertThrowsError(try parse(text), text) { XCTAssertEqual($0 as? LinkError, .invalidTarget, text) }
        }
    }

    func testControlCharactersAreRefusedEverywhere() {
        assertRefused("scriptrunnerbar://run/a%0Ab", .invalidCharacters)
        assertRefused("scriptrunnerbar://run/a%00b", .invalidCharacters)
        assertRefused("scriptrunnerbar://run/a.sh?args=x%0Arm%20-rf", .invalidCharacters)
        assertRefused("scriptrunnerbar://run/a.sh?args=x%0Dy", .invalidCharacters)
        assertRefused("scriptrunnerbar://run/a.sh?args=x%E2%80%A8y", .invalidCharacters)
        assertRefused("scriptrunnerbar://run/a.sh?mode%0A=x", .invalidCharacters)
    }

    func testBadArgumentNames() {
        assertRefused("scriptrunnerbar://run/a.sh?a%20b=1", .invalidCharacters)
        assertRefused("scriptrunnerbar://run/a.sh?1abc=1", .invalidCharacters)
        assertRefused("scriptrunnerbar://run/a.sh?$(id)=1", .invalidCharacters)
        assertRefused("scriptrunnerbar://run/a.sh?=1", .invalidCharacters)
    }

    func testDuplicateKeysAreRefusedNotMerged() {
        assertRefused("scriptrunnerbar://run/a.sh?args=x&args=y", .duplicate("args"))
        assertRefused("scriptrunnerbar://run/a.sh?mode=a&mode=b", .duplicate("mode"))
    }

    func testOversizedLinks() {
        assertRefused("scriptrunnerbar://run/a.sh?args=" + String(repeating: "x", count: 2001), .tooLarge)
        assertRefused("scriptrunnerbar://run/" + String(repeating: "x", count: 201), .tooLarge)
        let many = (0..<21).map { "k\($0)=1" }.joined(separator: "&")
        assertRefused("scriptrunnerbar://run/a.sh?\(many)", .tooLarge)
        XCTAssertNoThrow(try parse("scriptrunnerbar://run/a.sh?args=" + String(repeating: "x", count: 2000)))
    }

    func testBrokenPercentEncodingNeverCrashesOrRunsAnything() {
        // The URL layer may re-encode a bad escape or reject it; either way it can only be literal text.
        if let link = try? parse("scriptrunnerbar://run/a.sh?args=%ZZ") {
            XCTAssertEqual(link.arguments, "%ZZ")
        }
    }

    // MARK: - Building

    func testBuildingEncodesSpacesAndSymbols() {
        var link = ScriptLink(action: .run, target: "My Script.sh")
        link.arguments = "a b & c=d+e"
        XCTAssertEqual(link.url.absoluteString, "scriptrunnerbar://run/My%20Script.sh?args=a%20b%20%26%20c%3Dd%2Be")
    }

    func testBuildingOmitsWhatIsEmpty() {
        XCTAssertEqual(ScriptLink(action: .show, target: "a.sh").url.absoluteString, "scriptrunnerbar://show/a.sh")
    }

    func testEveryLinkParsesBackToItself() throws {
        let odd = [
            "plain", "with space", "a&b=c", "100%", "plus+sign", "quote\"s'", "unicode \u{00E9}\u{1F600}",
            "semi;colon|pipe$(x)`y`", "~/path", "a#b", "\\",
        ]
        for value in odd {
            var link = ScriptLink(action: .run, target: "Script \(value.prefix(3).filter { $0 != "/" && $0 != "\\" })")
            link.arguments = value
            link.named = ["mode": value, "other-name_1": "x"]
            link.background = true
            link.id = value.isEmpty ? nil : "/Users/me/\(value.replacingOccurrences(of: "/", with: "_")).sh"
            XCTAssertEqual(try ScriptLink.parse(link.url), link, "value: \(value)")
        }
        var made = ScriptLink(action: .new)
        made.newName = "My Tool"
        made.language = "python"
        XCTAssertEqual(try ScriptLink.parse(made.url), made)
    }
}
