import XCTest
@testable import WakaTime

final class HeartbeatProjectArgumentsTests: XCTestCase {
    // <<LAST_BRANCH>> only makes sense with <<LAST_PROJECT>>: with any other project, the last branch
    // belongs to a different repo (WAKA-20).
    private let lastProject = ["--alternate-project", "<<LAST_PROJECT>>", "--alternate-branch", "<<LAST_BRANCH>>"]

    func testUsesExplicitProjectRegardlessOfApp() {
        XCTAssertEqual(WakaTime.projectArguments(project: "repo", app: .chrome), ["--project", "repo"])
        XCTAssertEqual(WakaTime.projectArguments(project: "workspace", app: .slack), ["--project", "workspace"])
    }

    func testKeepsLastProjectFallbackForEditorsAndTerminals() {
        for app in [MonitoredApp.iterm2, .terminal, .warp, .xcode, .zed] {
            XCTAssertEqual(WakaTime.projectArguments(project: nil, app: app), lastProject)
        }
    }

    func testOmitsLastProjectFallbackForBrowsersAndCommunicationApps() {
        XCTAssertEqual(WakaTime.projectArguments(project: nil, app: .chrome), [])
        XCTAssertEqual(WakaTime.projectArguments(project: nil, app: .slack), [])
    }

    func testOmitsLastProjectFallbackForGenericApps() {
        XCTAssertEqual(WakaTime.projectArguments(project: nil, app: nil), [])
        XCTAssertEqual(WakaTime.projectArguments(project: nil, app: nil, bundleId: "app.t3code.nightly"), [])
    }

    // Terminals without a MonitoredApp case are monitored as generic apps but are still coding tools.
    func testKeepsLastProjectFallbackForGenericTerminals() {
        for bundleId in ["com.mitchellh.ghostty", "com.cmuxterm.app", "org.alacritty"] {
            XCTAssertEqual(
                WakaTime.projectArguments(project: nil, app: nil, bundleId: bundleId),
                lastProject,
                bundleId
            )
        }
    }
}
