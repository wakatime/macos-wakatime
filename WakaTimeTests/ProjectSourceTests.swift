import XCTest
@testable import WakaTime

// Each app's project detection and its last-project fallback live in ProjectSource, so these check the
// wakatime-cli arguments a window title ends up as (WAKA-36).
final class ProjectSourceTests: XCTestCase {
    private let lastProject = ["--alternate-project", "<<LAST_PROJECT>>", "--alternate-branch", "<<LAST_BRANCH>>"]
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ProjectSourceTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func arguments(app: MonitoredApp? = nil, bundleId: String? = nil, title: String?, version: String? = nil) -> [String] {
        let source = ProjectSource(app: app, bundleId: bundleId)
        return source.projectArguments(project: source.project(fromTitle: title, appVersion: version))
    }

    // MARK: Terminals

    func testGenericTerminalInARepoSendsTheRepo() throws {
        let repo = directory.appendingPathComponent("api")
        try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: repo.appendingPathComponent("src"), withIntermediateDirectories: true)

        for bundleId in ["com.mitchellh.ghostty", "com.cmuxterm.app", "org.alacritty"] {
            XCTAssertEqual(arguments(bundleId: bundleId, title: repo.appendingPathComponent("src").path), ["--project", "api"], bundleId)
        }
    }

    func testGenericTerminalOutsideARepoFallsBackToTheLastProject() {
        XCTAssertEqual(arguments(bundleId: "com.mitchellh.ghostty", title: directory.path), lastProject)
        XCTAssertEqual(arguments(bundleId: "com.mitchellh.ghostty", title: "vim notes.txt"), lastProject)
    }

    func testTerminalsWithACaseFallBackToTheLastProject() {
        for app in [MonitoredApp.iterm2, .terminal, .warp] {
            XCTAssertEqual(arguments(app: app, title: directory.path), lastProject, app.rawValue)
        }
    }

    // MARK: Zed

    func testZedSendsTheProjectFromEitherTitleOrder() {
        XCTAssertEqual(arguments(app: .zed, title: "api — main.swift", version: "0.162.0"), ["--project", "api"])
        XCTAssertEqual(arguments(app: .zed, title: "main.swift — api", version: "0.161.2"), ["--project", "api"])
    }

    func testZedWithoutAProjectFallsBackToTheLastProject() {
        XCTAssertEqual(arguments(app: .zed, title: "api, web — main.swift", version: "0.162.0"), lastProject)
        XCTAssertEqual(arguments(app: .zed, title: "main.swift", version: "0.162.0"), lastProject)
    }

    // MARK: Other apps

    func testXcodeFallsBackToTheLastProject() {
        XCTAssertEqual(arguments(app: .xcode, title: nil), lastProject)
    }

    func testT3CodeSendsItsProjectButNeverTheLastOne() {
        XCTAssertEqual(arguments(app: .t3code, title: "api / Add login"), ["--project", "api"])
        XCTAssertEqual(arguments(app: .t3code, title: "No project / Add login"), [])
    }

    func testGenericAppsNeverInheritTheLastProject() {
        // A folder-like title in an app that is not a terminal is not read as one.
        XCTAssertEqual(arguments(bundleId: "com.example.notes", title: directory.path), [])
        XCTAssertEqual(arguments(title: "Untitled"), [])
    }

    func testBrowsersAndChatAppsNeverInheritTheLastProject() {
        for app in [MonitoredApp.chrome, .safari, .slack] {
            XCTAssertEqual(arguments(app: app, title: directory.path), [], app.rawValue)
        }
    }

    func testOnlyTitleSourcesReadTheTitle() {
        XCTAssertTrue(ProjectSource(app: nil, bundleId: "org.alacritty").readsTitle)
        XCTAssertTrue(ProjectSource(app: .zed, bundleId: nil).readsTitle)
        XCTAssertTrue(ProjectSource(app: .t3code, bundleId: nil).readsTitle)
        XCTAssertFalse(ProjectSource(app: .slack, bundleId: nil).readsTitle)
        XCTAssertFalse(ProjectSource(app: .iterm2, bundleId: nil).readsTitle)
    }
}
