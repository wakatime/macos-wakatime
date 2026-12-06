import XCTest
@testable import WakaTime

// Ghostty, cmux and Alacritty show the working folder in the window title. WAKA-19 turns it into a
// project: the git repo it is in, else the folder under GitHub/, else nil (last project as before).
final class TerminalTitleParserTests: XCTestCase {
    private let home = "/Users/me"
    private let directories: Set<String> = [
        "/Users/me/code/api", "/Users/me/code/api/src", "/Users/me/code",
        "/Users/me/Scripts", "/Users/me/Documents/GitHub/scripts",
        "/Users/me/Documents/GitHub/wakatime/WakaTime",
    ]
    private let gitRoots: Set<String> = ["/Users/me/code/api", "/Users/me/Documents/GitHub/wakatime", "/Users/me"]

    private func project(_ title: String?) -> String? {
        TerminalTitleParser.project(
            from: title,
            home: home,
            isDirectory: { self.directories.contains($0) },
            isGitRoot: { self.gitRoots.contains($0) }
        )
    }

    func testAbsolutePathInsideRepoUsesRepoName() {
        XCTAssertEqual(project("/Users/me/code/api/src"), "api")
    }

    func testTildePath() {
        XCTAssertEqual(project("~/code/api"), "api")
    }

    func testEllipsisPathResolvedFromHome() {
        XCTAssertEqual(project("…/Documents/GitHub/wakatime/WakaTime"), "wakatime")
    }

    func testRepoBeatsGitHubFolderName() {
        XCTAssertEqual(project("~/Documents/GitHub/wakatime/WakaTime"), "wakatime")
    }

    func testGitHubFolderWhenNotARepo() {
        XCTAssertEqual(project("…/Documents/GitHub/scripts"), "scripts")
    }

    func testGitHubFolderOfRemotePath() {
        XCTAssertEqual(project("…/Documents/GitHub/Streamline"), "Streamline")
        XCTAssertEqual(project("/home/ops/GitHub/gods/roles"), "gods")
    }

    func testLeadingSymbolsAreSkipped() {
        XCTAssertEqual(project("🔔 …/Documents/GitHub/scripts"), "scripts")
    }

    func testHomeRepoIsNotAProject() {
        // A dotfiles repo in the home folder would otherwise claim every folder without its own repo.
        XCTAssertNil(project("~/Scripts"))
        XCTAssertNil(project("/Users/me/code"))
        XCTAssertNil(project("~"))
    }

    func testNotAPath() {
        XCTAssertNil(project(nil))
        XCTAssertNil(project(""))
        XCTAssertNil(project("zsh"))
        XCTAssertNil(project("FON"))
        XCTAssertNil(project("Ansible roles deprecation tasks"))
        XCTAssertNil(project("vim ~/code/api/main.go"))
    }

    func testGitHubWithoutFolder() {
        XCTAssertNil(project("…/Documents/GitHub"))
        XCTAssertNil(project("…/Documents/GitHub/"))
    }
}
