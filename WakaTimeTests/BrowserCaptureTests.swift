import XCTest
@testable import WakaTime

// Browser heartbeats come from one address read: a filtered site is a decision, not a read failure, and must
// never replay the last allowed site (WAKA-33). A failed read replays only briefly and only within the same
// foreground session, so a stale page is never reported indefinitely (WAKA-91).
final class BrowserCaptureTests: XCTestCase {
    private let allowed = "github.com/buluma/macos-wakatime/pull/18"
    private let denied = "bank.example.com/accounts"
    private var clock = Date(timeIntervalSinceReferenceDate: 0)

    private func makeReplay() -> HeartbeatReplay {
        HeartbeatReplay { [unowned self] in self.clock }
    }

    private func capture(
        _ url: String?,
        domainPreference: PropertiesManager.DomainPreferenceType = .domain,
        language: @escaping (String) -> String? = { _ in nil }
    ) -> HeartbeatCapture {
        MonitoringManager.browserCapture(
            url: url,
            isAllowed: { !$0.hasPrefix("bank.example.com") },
            domainPreference: domainPreference,
            language: language
        )
    }

    func testSwitchingFromAllowedToDeniedTabSendsNothingForTheDeniedTab() {
        var replay = makeReplay()
        var sink: [HeartbeatData] = []
        for url in [allowed, denied, nil] {
            if let heartbeat = replay.heartbeat(for: capture(url), bundleId: "com.google.Chrome", session: 1) {
                sink.append(heartbeat)
            }
        }

        XCTAssertEqual(sink.map(\.entity), ["github.com"])
    }

    func testTransientReadFailureStillReplaysTheLastAllowedSite() {
        var replay = makeReplay()
        let first = replay.heartbeat(for: capture(allowed), bundleId: "com.google.Chrome", session: 1)
        let replayed = replay.heartbeat(for: capture(nil), bundleId: "com.google.Chrome", session: 1)

        XCTAssertNotNil(first)
        XCTAssertEqual(replayed, first)
    }

    func testReplayIsKeptPerApp() {
        var replay = makeReplay()
        _ = replay.heartbeat(for: capture(allowed), bundleId: "com.google.Chrome", session: 1)
        _ = replay.heartbeat(for: capture(denied), bundleId: "com.apple.Safari", session: 1)

        XCTAssertNotNil(replay.heartbeat(for: .unavailable, bundleId: "com.google.Chrome", session: 1))
        XCTAssertNil(replay.heartbeat(for: .unavailable, bundleId: "com.apple.Safari", session: 1))
    }

    func testReplayStopsOnceTheLastCaptureIsTooOld() {
        var replay = makeReplay()
        let first = replay.heartbeat(for: capture(allowed), bundleId: "com.google.Chrome", session: 1)

        clock += 60
        XCTAssertEqual(replay.heartbeat(for: .unavailable, bundleId: "com.google.Chrome", session: 1), first)

        // The window runs from the last successful read, not from the last replay.
        clock += 61
        XCTAssertNil(replay.heartbeat(for: .unavailable, bundleId: "com.google.Chrome", session: 1))

        clock += 600
        XCTAssertNil(replay.heartbeat(for: .unavailable, bundleId: "com.google.Chrome", session: 1))
    }

    func testFreshCaptureRestartsTheReplayWindow() {
        var replay = makeReplay()
        _ = replay.heartbeat(for: capture(allowed), bundleId: "com.google.Chrome", session: 1)

        clock += 100
        let second = replay.heartbeat(for: capture(allowed), bundleId: "com.google.Chrome", session: 1)

        clock += 100
        XCTAssertEqual(replay.heartbeat(for: .unavailable, bundleId: "com.google.Chrome", session: 1), second)
    }

    func testNewForegroundSessionDoesNotReplayThePreviousOne() {
        var replay = makeReplay()
        _ = replay.heartbeat(for: capture(allowed), bundleId: "com.google.Chrome", session: 1)

        // The user switched away and back: the tab may have changed in between.
        XCTAssertNil(replay.heartbeat(for: .unavailable, bundleId: "com.google.Chrome", session: 2))
    }

    func testFailedReadAfterNavigatingToADeniedSiteReplaysNothing() {
        var replay = makeReplay()
        _ = replay.heartbeat(for: capture(allowed), bundleId: "com.google.Chrome", session: 1)
        XCTAssertNil(replay.heartbeat(for: capture(denied), bundleId: "com.google.Chrome", session: 1))

        clock += 1
        XCTAssertNil(replay.heartbeat(for: .unavailable, bundleId: "com.google.Chrome", session: 1))
    }

    func testDeniedAndUnreadableAddressesAreDistinct() {
        XCTAssertEqual(capture(denied), .filtered)
        XCTAssertEqual(capture(nil), .unavailable)
    }

    func testAllMetadataComesFromTheOneAddress() {
        var languageLookups: [String] = []
        let result = capture(allowed) { url in
            languageLookups.append(url)
            return "Swift"
        }

        XCTAssertEqual(result, .captured(HeartbeatData(
            entity: "github.com",
            entityType: .domain,
            project: "macos-wakatime",
            language: "Swift",
            category: .codereviewing
        )))
        XCTAssertEqual(languageLookups, [allowed])
    }

    func testUrlPreferenceKeepsTheFullAddress() {
        guard case .captured(let heartbeat) = capture(allowed, domainPreference: .url) else {
            return XCTFail("expected a captured heartbeat")
        }

        XCTAssertEqual(heartbeat.entity, allowed)
        XCTAssertEqual(heartbeat.entityType, .url)
    }

    func testProjectWithoutLanguageUsesLastLanguage() {
        guard case .captured(let heartbeat) = capture(allowed) else {
            return XCTFail("expected a captured heartbeat")
        }

        XCTAssertEqual(heartbeat.language, "<<LAST_LANGUAGE>>")
    }

    func testSiteWithoutProjectHasNoLanguageOrProject() {
        guard case .captured(let heartbeat) = capture("news.ycombinator.com/item?id=1") else {
            return XCTFail("expected a captured heartbeat")
        }

        XCTAssertEqual(heartbeat.entity, "news.ycombinator.com")
        XCTAssertNil(heartbeat.project)
        XCTAssertNil(heartbeat.language)
        XCTAssertEqual(heartbeat.category, .coding)
    }
}
