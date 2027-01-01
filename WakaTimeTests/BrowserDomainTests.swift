import XCTest
@testable import WakaTime

final class BrowserDomainTests: XCTestCase {
    func testFullAddressesKeepTheHostAndPort() {
        XCTAssertEqual(MonitoringManager.domainFromUrl("https://www.example.com/path?q=1"), "example.com")
        XCTAssertEqual(MonitoringManager.domainFromUrl("http://localhost:8080/app"), "localhost:8080")
        XCTAssertEqual(MonitoringManager.domainFromUrl("http://[::1]:8080/app"), "[::1]:8080")
        XCTAssertEqual(MonitoringManager.domainFromUrl("HTTPS://example.org"), "example.org")
    }

    func testSchemelessAddressesStripOnlyTheWwwLabel() {
        XCTAssertEqual(MonitoringManager.domainFromUrl("www.example.com:8080/app"), "example.com:8080")
        XCTAssertEqual(MonitoringManager.domainFromUrl("www2.example.org/path"), "www2.example.org")
    }
}
