import XCTest
@testable import WakaTime

// A monitored app can refuse Accessibility observers while it is still launching (WAKA-88).
final class ObserverSetupRetryTests: XCTestCase {
    // Holds scheduled work so a test can run it when it chooses, instead of waiting for the delay.
    private final class ManualScheduler {
        private(set) var delays: [TimeInterval] = []
        private var pending: [() -> Void] = []

        func schedule(_ delay: TimeInterval, _ work: @escaping () -> Void) {
            delays.append(delay)
            pending.append(work)
        }

        func runPending() {
            let work = pending
            pending = []
            work.forEach { $0() }
        }
    }

    private let app = NSRunningApplication.current
    private let scheduler = ManualScheduler()

    private func makeRetry(maxRetries: Int = 3) -> ObserverSetupRetry {
        ObserverSetupRetry(delay: 20, maxRetries: maxRetries, schedule: scheduler.schedule)
    }

    func testTransientFailureIsRetriedForTheSameSessionAfterTheDelay() {
        let sessions = ForegroundSessions()
        let session = sessions.begin(app)
        let retry = makeRetry()
        var retried: [(ForegroundSession, Int)] = []

        XCTAssertTrue(retry.failed(attempt: 0, session: session, sessions: sessions) { retried.append(($0, $1)) })
        XCTAssertTrue(retried.isEmpty, "the retry waits for the delay")
        XCTAssertEqual(scheduler.delays, [20])

        scheduler.runPending()

        XCTAssertEqual(retried.count, 1)
        XCTAssertEqual(retried.first?.0, session)
        XCTAssertEqual(retried.first?.1, 1)
    }

    func testRetryIsDroppedWhenTheAppSwitchesBeforeItRuns() {
        let sessions = ForegroundSessions()
        let session = sessions.begin(app)
        let retry = makeRetry()
        var retried = 0

        retry.failed(attempt: 0, session: session, sessions: sessions) { _, _ in retried += 1 }
        sessions.begin(app)
        scheduler.runPending()

        XCTAssertEqual(retried, 0)
    }

    func testRetriesStopAfterTheLimit() {
        let sessions = ForegroundSessions()
        let session = sessions.begin(app)
        let retry = makeRetry(maxRetries: 3)
        var attempts: [Int] = []

        // Every attempt fails again, as for an app that never exposes Accessibility.
        func setUp(_ session: ForegroundSession, _ attempt: Int) {
            attempts.append(attempt)
            retry.failed(attempt: attempt, session: session, sessions: sessions, retry: setUp)
        }

        XCTAssertTrue(retry.failed(attempt: 0, session: session, sessions: sessions, retry: setUp))
        for _ in 0..<5 { scheduler.runPending() }

        XCTAssertEqual(attempts, [1, 2, 3])
        XCTAssertFalse(retry.failed(attempt: 3, session: session, sessions: sessions, retry: setUp))
    }

    func testPermissionIsNotRecheckedWithinAMinuteOfTheLastCheck() {
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        var recheck = A11yPermissionRecheck(lastChecked: start)

        XCTAssertFalse(recheck.shouldCheck(at: start))
        XCTAssertFalse(recheck.shouldCheck(at: start.addingTimeInterval(59)))
    }

    func testPermissionIsRecheckedOnceAMinuteHasPassed() {
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        var recheck = A11yPermissionRecheck(lastChecked: start)

        XCTAssertTrue(recheck.shouldCheck(at: start.addingTimeInterval(60)))
        // The check just made starts the next minute.
        XCTAssertFalse(recheck.shouldCheck(at: start.addingTimeInterval(61)))
        XCTAssertTrue(recheck.shouldCheck(at: start.addingTimeInterval(120)))
    }
}
