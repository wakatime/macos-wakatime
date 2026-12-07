import XCTest
@testable import WakaTime

// GitHub Desktop's window title is always "GitHub Desktop"; the selected repository is only in the accessibility
// title of the toolbar's "Current Repository" button, which reads "Current Repository <name>" (WAKA-89).
final class GitHubDesktopRepositoryParserTests: XCTestCase {
    func testReadsRepositoryAfterTheLabel() {
        XCTAssertEqual(GitHubDesktopRepositoryParser.repository(from: "Current Repository macos-wakatime"), "macos-wakatime")
        XCTAssertEqual(GitHubDesktopRepositoryParser.repository(from: "Current Repository SL2"), "SL2")
    }

    // Repositories added from disk without a GitHub remote take their folder name, which may contain spaces.
    func testKeepsSpacesInTheRepository() {
        XCTAssertEqual(GitHubDesktopRepositoryParser.repository(from: "Current Repository My Notes"), "My Notes")
    }

    func testToleratesNewlinesBetweenLabelAndRepository() {
        XCTAssertEqual(GitHubDesktopRepositoryParser.repository(from: "Current Repository\nwakapi\n"), "wakapi")
    }

    // With nothing selected the button shows "Select a Repository", or "No Repositories" when none were added.
    func testNoRepositoryWithoutASelection() {
        XCTAssertNil(GitHubDesktopRepositoryParser.repository(from: "Current Repository Select a Repository"))
        XCTAssertNil(GitHubDesktopRepositoryParser.repository(from: "Current Repository No Repositories"))
    }

    func testNoRepositoryForOtherTitles() {
        for title in [nil, "", "Current Repository", "Current Repository   ", "Current Branch master", "GitHub Desktop"] as [String?] {
            XCTAssertNil(GitHubDesktopRepositoryParser.repository(from: title), String(describing: title))
        }
    }

    func testIsTheRepositoryButton() {
        XCTAssertTrue(GitHubDesktopRepositoryParser.isRepositoryButton(title: "Current Repository SL2"))
        XCTAssertTrue(GitHubDesktopRepositoryParser.isRepositoryButton(title: "Current Repository Select a Repository"))
        XCTAssertFalse(GitHubDesktopRepositoryParser.isRepositoryButton(title: "Current Worktree SL2"))
        XCTAssertFalse(GitHubDesktopRepositoryParser.isRepositoryButton(title: nil))
    }

    // Its web contents are only in the accessibility tree once AXManualAccessibility is set, which the watcher
    // does for Electron apps.
    func testGitHubDesktopIsElectron() {
        XCTAssertTrue(MonitoringManager.isAppElectron(for: "com.github.GitHubClient"))
    }
}
