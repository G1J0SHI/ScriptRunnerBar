import XCTest

final class CLIBundleTests: XCTestCase {
    func testExportThenImportOnAnotherFolder() throws {
        let source = try CLIFixture()
        try source.script("Git/standup.sh", "#!/bin/zsh\n# @name: Standup\necho hi\n")
        try source.script(".lib.sh", "helper() { :; }\n", executable: false)
        let bundle = source.path("out.srbundle")
        let exported = try source.run(["export", "-o", bundle])
        XCTAssertEqual(exported.code, 0, exported.err)
        XCTAssertTrue(exported.out.contains("Exported 2 files"), exported.out)

        let target = try CLIFixture()
        let dry = try target.run(["import", "--dry-run", bundle])
        XCTAssertTrue(dry.out.contains("Would add 2"), dry.out)
        XCTAssertFalse(target.exists("Git/standup.sh"), "a dry run writes nothing")

        let imported = try target.run(["import", bundle])
        XCTAssertEqual(imported.code, 0, imported.err)
        XCTAssertTrue(target.exists("Git/standup.sh") && target.exists(".lib.sh"))
        let run = try target.run(["run", "standup"])
        XCTAssertEqual(run.out.trimmingCharacters(in: .whitespacesAndNewlines), "hi", "and it runs: the executable bit came along")
    }

    func testExportRefusesAHardCodedSecretUnlessAllowed() throws {
        let fixture = try CLIFixture()
        try fixture.script("scan.sh", "#!/bin/zsh\nAPI_KEY=\"abcd1234efgh5678ijkl\"\necho $API_KEY\n")
        let refused = try fixture.run(["export", "-o", fixture.path("out.srbundle")])
        XCTAssertNotEqual(refused.code, 0)
        XCTAssertTrue(refused.err.contains("scan.sh:2"), refused.err)
        XCTAssertFalse(refused.err.contains("abcd1234efgh5678ijkl"), "the secret itself is never printed")
        XCTAssertFalse(fixture.exists("out.srbundle"))

        let allowed = try fixture.run(["export", "--allow-secrets", "-o", fixture.path("out.srbundle")])
        XCTAssertEqual(allowed.code, 0, allowed.err)
        XCTAssertTrue(fixture.exists("out.srbundle"))
    }

    func testImportNeverOverwritesWithoutBeingAsked() throws {
        let source = try CLIFixture()
        try source.script("a.sh", "#!/bin/zsh\necho theirs\n")
        _ = try source.run(["export", "-o", source.path("b.srbundle")])
        let target = try CLIFixture()
        try target.script("a.sh", "#!/bin/zsh\necho mine\n")
        let kept = try target.run(["import", source.path("b.srbundle")])
        XCTAssertTrue(kept.out.contains("kept yours: a.sh"), kept.out)
        XCTAssertEqual(try String(contentsOfFile: target.path("a.sh"), encoding: .utf8), "#!/bin/zsh\necho mine\n")
        _ = try target.run(["import", "--overwrite", source.path("b.srbundle")])
        XCTAssertEqual(try String(contentsOfFile: target.path("a.sh"), encoding: .utf8), "#!/bin/zsh\necho theirs\n")
    }

    func testAHostileBundleIsRejectedWhole() throws {
        let target = try CLIFixture()
        let files = [
            #"{"path":"ok.sh","executable":false,"text":"x"}"#,
            #"{"path":"../evil.sh","executable":true,"text":"x"}"#,
        ].joined(separator: ",")
        let hostile = #"{"format":"scriptrunnerbar-bundle","version":1,"files":["# + files + "]}"
        try hostile.write(toFile: target.path("evil.srbundle"), atomically: true, encoding: .utf8)
        let run = try target.run(["import", target.path("evil.srbundle")])
        XCTAssertNotEqual(run.code, 0)
        XCTAssertTrue(run.err.contains("isn\u{2019}t allowed"), run.err)
        XCTAssertFalse(target.exists("ok.sh"), "not even the harmless file was written")
    }

    func testMissingAndNonBundleFilesAreExplained() throws {
        let fixture = try CLIFixture()
        XCTAssertTrue(try fixture.run(["import", fixture.path("nope.srbundle")]).err.contains("Can\u{2019}t read"))
        try "hello".write(toFile: fixture.path("x.srbundle"), atomically: true, encoding: .utf8)
        XCTAssertTrue(try fixture.run(["import", fixture.path("x.srbundle")]).err.contains("isn\u{2019}t a ScriptRunnerBar bundle"))
    }
}
