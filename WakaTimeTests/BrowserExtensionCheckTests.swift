import XCTest
@testable import WakaTime

// The conflicting browser-extension check used to run again on every Today refresh unless it found an extension,
// and could run several requests at once (WAKA-110).
final class BrowserExtensionCheckTests: XCTestCase {
    private final class State {
        private let lock = NSLock()
        private var _clock = 1_000
        private var _requests = 0
        private var _warnings: [String] = []

        var clock: Int { locked { _clock } }
        var requests: Int { locked { _requests } }
        var warnings: [String] { locked { _warnings } }

        func advance(_ seconds: Int) { locked { _clock += seconds } }
        func request() { locked { _requests += 1 } }
        func warn(_ browser: String) { locked { _warnings.append(browser) } }

        private func locked<T>(_ body: () -> T) -> T {
            lock.lock()
            defer { lock.unlock() }
            return body()
        }
    }

    private let state = State()

    private func makeCheck(_ detect: @escaping () async -> BrowserExtensionCheck.Outcome) -> BrowserExtensionCheck {
        let state = state
        return BrowserExtensionCheck(
            now: { state.clock },
            detect: {
                state.request()
                return await detect()
            }
        )
    }

    // Runs the check if it is due and waits for it; false when it was not due.
    private func check(_ check: BrowserExtensionCheck) async -> Bool {
        guard let task = check.checkIfDue(warn: state.warn) else { return false }

        await task.value
        return true
    }

    func testNegativeResultIsNotRequestedAgainUntilTheRecheckInterval() async {
        let check = makeCheck { .none }

        let ranFirst = await self.check(check)
        XCTAssertTrue(ranFirst)
        state.advance(BrowserExtensionCheck.noneRecheckSeconds - 1)
        let ranEarly = await self.check(check)
        XCTAssertFalse(ranEarly)
        XCTAssertEqual(state.requests, 1)

        state.advance(1)
        let ranAgain = await self.check(check)
        XCTAssertTrue(ranAgain)
        XCTAssertEqual(state.requests, 2)
        XCTAssertEqual(state.warnings, [])
    }

    func testFailedRequestIsRetriedAfterTheFailureInterval() async {
        var outcomes: [BrowserExtensionCheck.Outcome] = [.failed, .found("Chrome")]
        let check = makeCheck { outcomes.removeFirst() }

        let ranFirst = await self.check(check)
        XCTAssertTrue(ranFirst)
        state.advance(BrowserExtensionCheck.failedRetrySeconds - 1)
        let ranEarly = await self.check(check)
        XCTAssertFalse(ranEarly, "a failed request must not be retried on every Today refresh")
        XCTAssertEqual(state.requests, 1)
        XCTAssertEqual(state.warnings, [])

        state.advance(1)
        let ranAgain = await self.check(check)
        XCTAssertTrue(ranAgain)
        XCTAssertEqual(state.requests, 2)
        XCTAssertEqual(state.warnings, ["Chrome"])
    }

    func testFoundExtensionWarnsOncePerTwelveHours() async {
        let check = makeCheck { .found("Firefox") }

        _ = await self.check(check)
        state.advance(Dependencies.twelveHours - 1)
        let ranEarly = await self.check(check)
        XCTAssertFalse(ranEarly)
        XCTAssertEqual(state.warnings, ["Firefox"])

        state.advance(1)
        _ = await self.check(check)
        XCTAssertEqual(state.warnings, ["Firefox", "Firefox"])
        XCTAssertEqual(state.requests, 2)
    }

    func testIntervalsAreOrdered() {
        XCTAssertLessThan(BrowserExtensionCheck.failedRetrySeconds, BrowserExtensionCheck.noneRecheckSeconds)
        XCTAssertLessThan(BrowserExtensionCheck.noneRecheckSeconds, Dependencies.twelveHours)
        // Today refreshes at most every two minutes; a failed check must wait longer than that.
        XCTAssertGreaterThan(BrowserExtensionCheck.failedRetrySeconds, 120)
    }

    func testOverlappingCallsShareOneRequest() async {
        let gate = Gate()
        let check = makeCheck {
            await gate.wait()
            return .none
        }

        let first = check.checkIfDue(warn: state.warn)
        XCTAssertNotNil(first)
        for _ in 0..<16 {
            XCTAssertNil(check.checkIfDue(warn: state.warn), "a check is already running")
        }

        await gate.open()
        await first?.value
        XCTAssertEqual(state.requests, 1)
    }
}

private actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }

        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}
