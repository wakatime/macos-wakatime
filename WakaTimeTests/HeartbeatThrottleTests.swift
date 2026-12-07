import XCTest
@testable import WakaTime
// Category alone also names the Objective-C runtime type.
import enum WakaTime.Category

final class HeartbeatThrottleTests: XCTestCase {
    private func claim(
        _ throttle: HeartbeatThrottle,
        entity: String = "main.swift",
        time: Int = 1_000,
        isWrite: Bool = false,
        category: Category = .coding
    ) -> Bool {
        throttle.claim(entity: entity, time: time, isWrite: isWrite, category: category) { true } != nil
    }

    // The watcher and Accessibility callbacks report activity from different threads (WAKA-34).
    func testConcurrentDuplicateActivityProducesOneHeartbeat() {
        let throttle = HeartbeatThrottle()
        let lock = NSLock()
        var sent = 0

        DispatchQueue.concurrentPerform(iterations: 64) { _ in
            if claim(throttle, entity: "other.swift") {
                lock.lock()
                sent += 1
                lock.unlock()
            }
        }

        XCTAssertEqual(sent, 1)
    }

    func testRepeatedActivityWithinTwoMinutesIsDropped() {
        let throttle = HeartbeatThrottle()
        XCTAssertTrue(claim(throttle, entity: "other.swift", time: 1_000))
        XCTAssertFalse(claim(throttle, entity: "other.swift", time: 1_120))
        XCTAssertTrue(claim(throttle, entity: "other.swift", time: 1_121))
    }

    func testWritesAndCategoryChangesAreSentImmediately() {
        let throttle = HeartbeatThrottle()
        XCTAssertTrue(claim(throttle, entity: "other.swift"))
        XCTAssertTrue(claim(throttle, entity: "other.swift", isWrite: true))
        XCTAssertTrue(claim(throttle, entity: "other.swift", category: .building))
    }

    func testNewEntityIsSentImmediately() {
        let throttle = HeartbeatThrottle()
        XCTAssertTrue(claim(throttle, entity: "a.swift"))
        XCTAssertTrue(claim(throttle, entity: "b.swift"))
    }

    func testActivityDroppedByPrepareIsNotRecorded() {
        let throttle = HeartbeatThrottle()
        XCTAssertNil(throttle.claim(entity: "a.swift", time: 1_000, isWrite: false, category: .coding) { nil as Int? })
        XCTAssertTrue(claim(throttle, entity: "a.swift", time: 1_001))
    }

    // A heartbeat that never reached wakatime-cli must not hold back the next one (WAKA-108).
    func testReleasedClaimDoesNotThrottleTheNextHeartbeat() {
        let throttle = HeartbeatThrottle()
        XCTAssertTrue(claim(throttle, entity: "a.swift", time: 1_000))
        XCTAssertTrue(claim(throttle, entity: "b.swift", time: 1_010))
        throttle.release(entity: "b.swift", time: 1_010, category: .coding)

        XCTAssertTrue(claim(throttle, entity: "b.swift", time: 1_011))
    }

    func testReleaseRestoresTheHeartbeatSentBefore() {
        let throttle = HeartbeatThrottle()
        XCTAssertTrue(claim(throttle, entity: "a.swift", time: 1_000))
        XCTAssertTrue(claim(throttle, entity: "b.swift", time: 1_010))
        throttle.release(entity: "b.swift", time: 1_010, category: .coding)

        XCTAssertFalse(claim(throttle, entity: "a.swift", time: 1_020))
    }

    // By the time a launch fails, a newer heartbeat may already have been claimed; releasing the failed one
    // must not undo it.
    func testReleaseKeepsANewerClaim() {
        let throttle = HeartbeatThrottle()
        XCTAssertTrue(claim(throttle, entity: "a.swift", time: 1_000))
        XCTAssertTrue(claim(throttle, entity: "b.swift", time: 1_010))
        throttle.release(entity: "a.swift", time: 1_000, category: .coding)

        XCTAssertFalse(claim(throttle, entity: "b.swift", time: 1_020))
    }

    func testPrepareIsSkippedForThrottledActivity() {
        let throttle = HeartbeatThrottle()
        XCTAssertTrue(claim(throttle, entity: "a.swift"))

        var prepared = false
        _ = throttle.claim(entity: "a.swift", time: 1_001, isWrite: false, category: .coding) { () -> Int? in
            prepared = true
            return 1
        }

        XCTAssertFalse(prepared)
    }
}
