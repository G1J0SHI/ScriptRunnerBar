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

    func testFavoritesComeFirstAndLeaveTheirFolder() {
        let ship = script("ship.sh", in: "deploy")
        let top = script("top.sh")
        let sections = ScriptSection.sections(
            of: [top, ship, script("rollback.sh", in: "deploy")],
            favorites: [ship.id]
        )

        XCTAssertEqual(sections.map(\.title), [ScriptSection.favoritesTitle, nil, "deploy"])
        XCTAssertEqual(sections[0].scripts, [ship])
        XCTAssertTrue(sections[0].isFavorites)
        XCTAssertEqual(sections[2].scripts.map(\.filename), ["rollback.sh"], "each script appears once")
    }

    func testAFolderNamedFavoritesDoesNotCollideWithFavorites() {
        let pinned = script("a.sh")
        let sections = ScriptSection.sections(
            of: [pinned, script("b.sh", in: "Favorites")],
            favorites: [pinned.id]
        )

        XCTAssertEqual(Set(sections.map(\.id)).count, 2)
    }

    func testFolderEmptiedByFavoritesDisappears() {
        let only = script("only.sh", in: "tools")
        let sections = ScriptSection.sections(of: [only], favorites: [only.id])

        XCTAssertEqual(sections.map(\.isFavorites), [true])
    }

    private func builtIn(_ filename: String) throws -> Script {
        let tool = try XCTUnwrap(Toolbox.scripts.first { $0.filename == filename })
        return Script(builtIn: tool, cachedIn: URL(fileURLWithPath: "/cache"))
    }

    func testBuiltInsComeLastGroupedByCategory() throws {
        let sections = ScriptSection.sections(of: [
            try builtIn("git-dashboard.sh"),
            script("a.sh", in: "PLO"),
            try builtIn("git-standup.sh"),
            try builtIn("kill-port.sh"),
            script("b.sh", in: "Tools"),
        ])

        XCTAssertEqual(sections.map(\.title), ["PLO", "Tools", "Git", "Git", "Network"])
        XCTAssertEqual(sections.map(\.toolboxCategory), [nil, nil, .git, .git, .network])
    }

    func testConsecutiveBuiltInsShareASection() throws {
        let sections = ScriptSection.sections(of: [try builtIn("git-dashboard.sh"), try builtIn("git-standup.sh")])
        XCTAssertEqual(sections.map(\.scripts.count), [2])
    }

    func testAUserFolderNamedLikeACategoryStaysSeparate() throws {
        let sections = ScriptSection.sections(of: [script("mine.sh", in: "Git"), try builtIn("git-dashboard.sh")])

        XCTAssertEqual(sections.map(\.toolboxCategory), [nil, .git], "a folder name never makes scripts built-in")
        XCTAssertEqual(Set(sections.map(\.id)).count, 2)
    }

    func testFavoritesSectionIsNeverABuiltInSection() throws {
        let pinned = try builtIn("uuid.sh")
        let sections = ScriptSection.sections(of: [pinned], favorites: [pinned.id])

        XCTAssertEqual(sections.map(\.isFavorites), [true])
        XCTAssertNil(sections.first?.toolboxCategory)
    }
}
