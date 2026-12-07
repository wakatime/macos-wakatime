import XCTest
@testable import WakaTime

// Today is refreshed off the caller's thread, one CLI run at a time, keeping the last good text when a run
// fails (WAKA-107).
final class TodayRefresherTests: XCTestCase {
    private let queue = DispatchQueue(label: "TodayRefresherTests")
    private var clock = 1_000
    private let lock = NSLock()

    private func makeRefresher(fetch: @escaping () -> String?) -> TodayRefresher {
        TodayRefresher(queue: queue, now: { [unowned self] in
            self.lock.lock()
            defer { self.lock.unlock() }
            return self.clock
        }, fetch: fetch)
    }

    private func advance(_ seconds: Int) {
        lock.lock()
        clock += seconds
        lock.unlock()
    }

    // Waits for the refresh this call starts, or returns what the refresher hands back straight away.
    private func refresh(_ refresher: TodayRefresher) -> String? {
        let done = expectation(description: "refresh")
        var result: String?
        refresher.refresh { text in
            result = text
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        return result
    }

    func testOverlappingCallersShareOneRunAndDoNotBlock() {
        let release = DispatchSemaphore(value: 0)
        let counter = NSLock()
        var runs = 0
        let refresher = makeRefresher {
            counter.lock()
            runs += 1
            counter.unlock()
            release.wait()
            return "1 hr 5 mins"
        }

        let finished = expectation(description: "first run finished")
        refresher.refresh { text in
            XCTAssertEqual(text, "1 hr 5 mins")
            finished.fulfill()
        }

        // The run above is still blocked in the CLI: these must return without waiting for it or starting another.
        let returned = expectation(description: "overlapping callers returned")
        returned.expectedFulfillmentCount = 32
        DispatchQueue.concurrentPerform(iterations: 32) { _ in
            refresher.refresh { text in
                XCTAssertEqual(text, "")
                returned.fulfill()
            }
        }
        wait(for: [returned], timeout: 5)

        release.signal()
        wait(for: [finished], timeout: 5)

        counter.lock()
        XCTAssertEqual(runs, 1)
        counter.unlock()
    }

    func testSuccessIsCachedForTwoMinutes() {
        var runs = 0
        let refresher = makeRefresher {
            runs += 1
            return "\(runs) mins"
        }

        XCTAssertEqual(refresh(refresher), "1 mins")
        advance(TodayRefresher.cacheSeconds - 1)
        XCTAssertEqual(refresh(refresher), "1 mins")
        advance(1)
        XCTAssertEqual(refresh(refresher), "2 mins")
        XCTAssertEqual(runs, 2)
    }

    func testFailedRefreshKeepsLastGoodTextAndRetriesSooner() {
        var results: [String?] = ["3 mins", nil, "4 mins"]
        var runs = 0
        let refresher = makeRefresher {
            runs += 1
            return results.removeFirst()
        }

        XCTAssertEqual(refresh(refresher), "3 mins")
        advance(TodayRefresher.cacheSeconds)
        XCTAssertEqual(refresh(refresher), "3 mins", "a failed run must not blank the status bar")
        XCTAssertEqual(runs, 2)

        advance(TodayRefresher.retrySeconds - 1)
        XCTAssertEqual(refresh(refresher), "3 mins")
        XCTAssertEqual(runs, 2, "no retry before the retry interval")

        advance(1)
        XCTAssertEqual(refresh(refresher), "4 mins")
        XCTAssertEqual(runs, 3)
        XCTAssertLessThan(TodayRefresher.retrySeconds, TodayRefresher.cacheSeconds)
    }

    func testEmptyOutputFromASuccessfulRunIsShown() {
        var results: [String?] = ["3 mins", ""]
        let refresher = makeRefresher { results.removeFirst() }

        XCTAssertEqual(refresh(refresher), "3 mins")
        advance(TodayRefresher.cacheSeconds)
        XCTAssertEqual(refresh(refresher), "")
    }
}
