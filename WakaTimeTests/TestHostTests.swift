import XCTest
@testable import WakaTime

// The tests run inside WakaTime.app. Its startup (installing wakatime-cli, watching the frontmost app, fetching
// Today from the configured server, writing the user's log) must not run there: it acts on the real
// ~/.wakatime.cfg and ~/.wakatime, and could send heartbeats under the test host.
final class TestHostTests: XCTestCase {
    func testHostRunsWithoutTheAppDelegate() {
        XCTAssertTrue(RunMode.isTestHost)
        XCTAssertNil(NSApplication.shared.delegate)
    }

    func testTestHostIsDetectedFromTheXCTestEnvironment() {
        XCTAssertTrue(RunMode.isTestHost(environment: ["XCTestConfigurationFilePath": "/tmp/x.xctestconfiguration"]))
        XCTAssertTrue(RunMode.isTestHost(environment: ["XCTestBundlePath": "/tmp/WakaTimeTests.xctest"]))
        XCTAssertFalse(RunMode.isTestHost(environment: [:]))
        XCTAssertFalse(RunMode.isTestHost(environment: ["HOME": "/Users/someone"]))
    }
}
