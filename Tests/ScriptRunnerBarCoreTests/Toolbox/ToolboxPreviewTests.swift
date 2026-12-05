@testable import ScriptRunnerBarCore
import XCTest

/// What the picker tells you about a built-in before you add it, and the packs that group them.
final class ToolboxPreviewTests: XCTestCase {
    private func tool(_ filename: String) throws -> ToolboxScript {
        try XCTUnwrap(Toolbox.scripts.first { $0.filename == filename }, "no built-in named \(filename)")
    }

    // MARK: - Effects

    func testEveryDeclaredEffectBelongsToARealScript() {
        let filenames = Set(Toolbox.scripts.map(\.filename))
        for (filename, effects) in ToolboxEffects.declared {
            XCTAssertTrue(filenames.contains(filename), "\(filename) is declared but isn't a built-in")
            XCTAssertFalse(effects.isEmpty, "\(filename) is declared with nothing")
        }
    }

    /// The drift guard. If a script gains one of these commands and nobody declared what it does, this fails.
    func testAScriptThatChangesSomethingSaysSo() {
        let risky: [(effect: ToolboxEffect, pattern: String)] = [
            (.settings, #"defaults write|launchctl bootstrap|set dark mode|dscacheutil|caffeinate"#),
            (.admin, #"with administrator privileges"#),
            (.server, #"http\.server"#),
            (.files, #"\bmkdir\b|os\.rename|>>\s*["$]"#),
            (.repositories, #"merge --ff-only"#),
            (.commits, #"reset -q --soft|reset --soft HEAD|worktree add"#),
            (.processes, #"\bkill -9\b"#),
            (.simulator, #"simctl (openurl|push|io|ui|status_bar)"#),
        ]
        for script in Toolbox.scripts {
            let code = script.contents.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }.joined(separator: "\n")
            for (effect, pattern) in risky where code.range(of: pattern, options: .regularExpression) != nil {
                XCTAssertTrue(script.effects.contains(effect), "\(script.filename) does something that \(effect) describes, but doesn't declare it")
            }
        }
    }

    func testClipboardUseIsFoundWhereItHappensAndNotFromTheSharedHelpers() throws {
        XCTAssertTrue(try tool("format-json.py").effects.contains(.clipboardWrite), "calls copy()")
        XCTAssertTrue(try tool("uuid.sh").effects.contains(.clipboardWrite), "calls pbcopy")
        XCTAssertTrue(try tool("regex-test.py").effects.contains(.clipboardRead), "calls paste()")
        XCTAssertTrue(try Set(tool("clipboard-clean.sh").effects).isSuperset(of: [.clipboardRead, .clipboardWrite]))
        // Python scripts carry copy() and paste() definitions whether or not they call them.
        XCTAssertFalse(try tool("timestamp.py").effects.contains(.clipboardRead), "defines paste() but never calls it")
        XCTAssertEqual(try tool("git-dashboard.sh").effects, [], "a read-only report claims nothing")
    }

    func testEffectsComeBackInAFixedOrderWithoutRepeats() throws {
        let effects = try tool("clipboard-history.sh").effects
        XCTAssertEqual(effects, ToolboxEffect.allCases.filter(effects.contains))
        XCTAssertEqual(Set(effects).count, effects.count)
        XCTAssertTrue(effects.contains(.files) && effects.contains(.settings), "it keeps history files and runs a background watcher")
    }

    func testKnownRiskyScriptsAreDescribedHonestly() throws {
        XCTAssertEqual(try tool("kill-port.sh").effects, [.processes])
        XCTAssertEqual(try tool("serve-folder.sh").effects, [.server])
        XCTAssertEqual(try tool("git-sync-all.sh").effects, [.repositories])
        XCTAssertTrue(try tool("flush-dns.sh").effects.contains(.admin))
        XCTAssertEqual(try tool("switch-xcode.sh").effects, [.settings, .admin])
        XCTAssertEqual(try tool("git-undo-commit.sh").effects, [.commits])
    }

    func testEveryEffectHasAPlainTitle() {
        for effect in ToolboxEffect.allCases {
            XCTAssertFalse(effect.title.isEmpty)
            XCTAssertFalse(effect.title.hasSuffix("."))
        }
    }

    func testTheArgumentsAPreviewShowsAreTheOnesTheFormAsksFor() throws {
        let rename = try tool("bulk-rename.py")
        XCTAssertEqual(rename.arguments.map(\.name), rename.metadata.arguments.map(\.name))
        XCTAssertFalse(rename.arguments.isEmpty)
        XCTAssertTrue(try tool("git-dashboard.sh").arguments.allSatisfy { !$0.isRequired }, "it runs with nothing typed")
    }

    // MARK: - Starter packs

    func testEveryPackListsOnlyRealBuiltInsOnce() {
        let filenames = Set(Toolbox.scripts.map(\.filename))
        for pack in StarterPack.all {
            XCTAssertEqual(Set(pack.filenames).count, pack.filenames.count, "\(pack.title) lists a script twice")
            for name in pack.filenames { XCTAssertTrue(filenames.contains(name), "\(pack.title) lists \(name), which isn't a built-in") }
            XCTAssertEqual(pack.scriptIDs.count, pack.filenames.count, "\(pack.title) resolves every name")
        }
    }

    func testPacksAreSmallEnoughToBeAStartAndDistinct() {
        for pack in StarterPack.all {
            XCTAssertTrue((5...20).contains(pack.filenames.count), "\(pack.title) has \(pack.filenames.count) scripts")
            XCTAssertFalse(pack.summary.isEmpty)
        }
        XCTAssertEqual(Set(StarterPack.all.map(\.id)).count, StarterPack.all.count)
        XCTAssertEqual(Set(StarterPack.all.map(\.title)).count, StarterPack.all.count)
    }

    func testEveryBuiltInCategoryIsReachableFromSomePack() {
        let covered = Set(StarterPack.all.flatMap(\.scriptIDs))
        let categories = Set(Toolbox.scripts.filter { covered.contains($0.id) }.map(\.category))
        XCTAssertEqual(categories, Set(ToolboxCategory.allCases), "someone starting from a pack never sees a whole category")
    }

    func testAPackIsFullySelectedOnlyWhenEveryScriptIs() throws {
        let pack = try XCTUnwrap(StarterPack.all.first)
        XCTAssertFalse(pack.isFullySelected(in: []))
        XCTAssertTrue(pack.isFullySelected(in: pack.scriptIDs))
        XCTAssertFalse(try pack.isFullySelected(in: pack.scriptIDs.subtracting([XCTUnwrap(pack.scriptIDs.first)])))
        XCTAssertTrue(pack.isFullySelected(in: Set(Toolbox.scripts.map(\.id))))
    }
}
