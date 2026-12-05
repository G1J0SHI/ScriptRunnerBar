@testable import ScriptRunnerBarCore
import XCTest

final class ScriptSectionTests: XCTestCase {
    private func script(_ name: String, in group: String? = nil) -> Script {
        Script(url: URL(fileURLWithPath: "/scripts/\(group.map { $0 + "/" } ?? "")\(name)"), group: group)
    }

    func testNoScriptsGiveNoSections() {
        XCTAssertEqual(ScriptSection.sections(of: []), [])
    }

    func testOneSectionPerFolderInDiscoveryOrder() {
        let sections = ScriptSection.sections(of: [
            script("top.sh"),
            script("ship.sh", in: "deploy"),
            script("rollback.sh", in: "deploy"),
            script("go.sh", in: "deploy/prod"),
        ])

        XCTAssertEqual(sections.map(\.title), [nil, "deploy", "deploy/prod"])
        XCTAssertEqual(sections[1].scripts.map(\.filename), ["ship.sh", "rollback.sh"])
        XCTAssertEqual(sections.map(\.id), ["", "deploy", "deploy/prod"], "ids are unique per section")
    }

    func testFavoritesComeFirstAndStayInTheirFolder() {
        let ship = script("ship.sh", in: "deploy")
        let top = script("top.sh")
        let sections = ScriptSection.sections(
            of: [top, ship, script("rollback.sh", in: "deploy")],
            favorites: [ship.id]
        )

        XCTAssertEqual(sections.map(\.title), [ScriptSection.favoritesTitle, ScriptSection.restTitle, "deploy"])
        XCTAssertEqual(sections[0].scripts, [ship])
        XCTAssertTrue(sections[0].isFavorites)
        XCTAssertEqual(sections[2].scripts.map(\.filename), ["ship.sh", "rollback.sh"], "a favorite is still in its own folder")
    }

    private func manyScripts(_ count: Int) -> [Script] {
        (1...count).map { script("s\($0).sh", in: $0 <= count / 2 ? nil : "deploy") }
    }

    func testRecentScriptsGetTheirOwnSectionAfterFavoritesAndStayInTheirFolder() {
        let all = manyScripts(10)
        let favorite = all[0], recent = [all[3].id, all[1].id, all[0].id, "gone"]
        let sections = ScriptSection.sections(of: all, favorites: [favorite.id], recent: recent)

        XCTAssertEqual(sections.prefix(2).map(\.title), [ScriptSection.favoritesTitle, ScriptSection.recentTitle])
        XCTAssertEqual(sections[1].scripts.map(\.id), [all[3].id, all[1].id], "newest first; a favorite or a missing script isn't repeated")
        XCTAssertTrue(sections[1].isRecent)
        let elsewhere = sections.filter { !$0.isRecent && !$0.isFavorites }.flatMap(\.scripts).map(\.id)
        XCTAssertTrue(elsewhere.contains(all[3].id) && elsewhere.contains(all[1].id), "a recent script is still in its own place")
        XCTAssertEqual(elsewhere.count, all.count, "every script is still in its own place, favorite or not")
        XCTAssertEqual(Set(sections.map(\.id)).count, sections.count, "section ids stay unique")
    }

    func testScriptsOutsideAnyFolderGetAHeadingOnlyWhenSomethingSitsAboveThem() {
        let all = manyScripts(10)
        let plain = ScriptSection.sections(of: all)
        XCTAssertNil(plain.first?.title, "nothing above them, so no heading is needed")
        XCTAssertFalse(plain.contains { $0.isRest })

        let withRecent = ScriptSection.sections(of: all, recent: [all[1].id])
        XCTAssertEqual(withRecent.map(\.title), [ScriptSection.recentTitle, ScriptSection.restTitle, "deploy"])
        XCTAssertTrue(withRecent[1].isRest)
        XCTAssertEqual(withRecent[1].scripts.count, 5, "every top-level script, the recent one included")
    }

    func testTheRestHeadingNeverClashesWithAFolderCalledScripts() {
        let all = [script("top.sh"), script("a.sh", in: "Scripts")] + manyScripts(8)
        let sections = ScriptSection.sections(of: all, favorites: [all[0].id])
        XCTAssertEqual(sections.filter { $0.title == ScriptSection.restTitle }.count, 2)
        XCTAssertEqual(Set(sections.map(\.id)).count, sections.count, "ids stay unique")
    }

    func testRecentIsCappedAndWaitsUntilTheListIsLongEnoughToNeedIt() {
        let long = manyScripts(ScriptSection.minimumScriptsForRecent + 5)
        let capped = ScriptSection.sections(of: long, recent: long.map(\.id))
        XCTAssertEqual(capped.first { $0.isRecent }?.scripts.count, ScriptSection.recentLimit)

        let short = manyScripts(ScriptSection.minimumScriptsForRecent - 1)
        XCTAssertFalse(ScriptSection.sections(of: short, recent: short.map(\.id)).contains { $0.isRecent }, "a short list doesn't need it")
    }

    func testNoRecentMeansNoRecentSection() {
        XCTAssertFalse(ScriptSection.sections(of: manyScripts(12)).contains { $0.isRecent })
        XCTAssertFalse(ScriptSection.sections(of: manyScripts(12), recent: ["nothing-like-it"]).contains { $0.isRecent })
    }

    func testAFolderNamedFavoritesDoesNotCollideWithFavorites() {
        let pinned = script("a.sh")
        let sections = ScriptSection.sections(
            of: [pinned, script("b.sh", in: "Favorites")],
            favorites: [pinned.id]
        )

        XCTAssertEqual(Set(sections.map(\.id)).count, 3, "the shortcut, the top level and the folder")
    }

    func testAFolderWhoseOnlyScriptIsAFavoriteStillShowsIt() {
        let only = script("only.sh", in: "tools")
        let sections = ScriptSection.sections(of: [only], favorites: [only.id])

        XCTAssertEqual(sections.map(\.isFavorites), [true, false])
        XCTAssertEqual(sections.last?.title, "tools")
    }

    private func builtIn(_ filename: String) throws -> Script {
        let tool = try XCTUnwrap(Toolbox.scripts.first { $0.filename == filename })
        return Script(builtIn: tool, cachedIn: URL(fileURLWithPath: "/cache"))
    }

    func testBuiltInsComeLastGroupedByCategory() throws {
        let sections = try ScriptSection.sections(of: [
            builtIn("git-dashboard.sh"),
            script("a.sh", in: "PLO"),
            builtIn("git-standup.sh"),
            builtIn("kill-port.sh"),
            script("b.sh", in: "Tools"),
        ])

        XCTAssertEqual(sections.map(\.title), ["PLO", "Tools", "Git", "Git", "Network"])
        XCTAssertEqual(sections.map(\.toolboxCategory), [nil, nil, .git, .git, .network])
    }

    func testConsecutiveBuiltInsShareASection() throws {
        let sections = try ScriptSection.sections(of: [builtIn("git-dashboard.sh"), builtIn("git-standup.sh")])
        XCTAssertEqual(sections.map(\.scripts.count), [2])
    }

    func testAUserFolderNamedLikeACategoryStaysSeparate() throws {
        let sections = try ScriptSection.sections(of: [script("mine.sh", in: "Git"), builtIn("git-dashboard.sh")])

        XCTAssertEqual(sections.map(\.toolboxCategory), [nil, .git], "a folder name never makes scripts built-in")
        XCTAssertEqual(Set(sections.map(\.id)).count, 2)
    }

    func testFavoritesSectionIsNeverABuiltInSection() throws {
        let pinned = try builtIn("uuid.sh")
        let sections = ScriptSection.sections(of: [pinned], favorites: [pinned.id])

        XCTAssertEqual(sections.map(\.isFavorites), [true, false])
        XCTAssertNil(sections.first?.toolboxCategory)
        XCTAssertEqual(sections.last?.toolboxCategory, pinned.builtIn?.category, "and it is still listed under its category")
    }
}
