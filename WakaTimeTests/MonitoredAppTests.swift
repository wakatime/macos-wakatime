import XCTest
@testable import WakaTime

final class MonitoredAppTests: XCTestCase {
    // Helium monitored as a generic app sent tab titles as app heartbeats, which bypassed the
    // browsing allowlist and inherited the last coding project.
    func testRecognizesHeliumAsBrowser() {
        XCTAssertEqual(MonitoredApp(from: "net.imput.helium"), .helium)
        XCTAssertTrue(MonitoringManager.isAppBrowser(for: "net.imput.helium"))
    }
}
