import XCTest
@testable import WakaTime

final class BrowserFilterTests: XCTestCase {
    func testRuleEditsAndModeChangesApplyOnTheNextPoll() {
        let url = "example.com/docs"
        let rule = #"^https://example\.com/"#

        XCTAssertTrue(FilterManager.filterBrowsedSites(url, type: .allowlist, list: rule))
        XCTAssertFalse(FilterManager.filterBrowsedSites(url, type: .denylist, list: rule))
        XCTAssertTrue(FilterManager.filterBrowsedSites(url, type: .denylist, list: "other"))
        XCTAssertFalse(FilterManager.filterBrowsedSites(url, type: .allowlist, list: "other"))
    }

    func testBlankOrInvalidPatternsDoNotOverrideValidRules() {
        let list = "[\n  ^example\\.com/日本語  \n\n"
        XCTAssertTrue(FilterManager.filterBrowsedSites("example.com/日本語", type: .allowlist, list: list))
        XCTAssertFalse(FilterManager.filterBrowsedSites("other.org", type: .allowlist, list: list))
        XCTAssertFalse(FilterManager.filterBrowsedSites("example.com", type: .allowlist, list: ""))
        XCTAssertTrue(FilterManager.filterBrowsedSites("example.com", type: .denylist, list: ""))
    }
}
