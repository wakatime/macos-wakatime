import XCTest
@testable import WakaTime

final class HeartbeatPollerTests: XCTestCase {
    private let queue = DispatchQueue(label: "HeartbeatPollerTests")
    private let sample = HeartbeatData(entity: "example.com", entityType: .domain, category: .browsing)

    func testRepeatedTicksDoNotQueueMoreReads() {
        let poller = HeartbeatPoller(queue: queue)
        var reads = 0
        let read: () -> HeartbeatData? = {
            reads += 1
            return nil
        }
        queue.suspend()
        for _ in 0..<10 {
            poller.poll(bundleId: "app", read: read) { _ in XCTFail() }
        }
        queue.resume()
        queue.sync {}
        XCTAssertEqual(reads, 1)

        poller.poll(bundleId: "app", read: read) { _ in XCTFail() }
        queue.sync {}
        XCTAssertEqual(reads, 2)
    }

    func testSwitchingAwayAndBackDiscardsInFlightResultAndDoesNotCacheIt() {
        let poller = HeartbeatPoller(queue: queue)
        let started = DispatchSemaphore(value: 0)
        let finish = DispatchSemaphore(value: 0)
        poller.poll(bundleId: "app", read: {
            started.signal()
            finish.wait()
            return self.sample
        }) { _ in XCTFail("Sent the old app's heartbeat") }

        XCTAssertEqual(started.wait(timeout: .now() + 5), .success)
        poller.cancel()
        var readAgain = false
        poller.poll(bundleId: "app", read: {
            readAgain = true
            return nil
        }) { _ in XCTFail("Reused the cancelled result") }
        finish.signal()
        queue.sync {}
        XCTAssertTrue(readAgain)
    }

    func testOnlyNonBrowsersReuseTheLastValidResult() {
        let poller = HeartbeatPoller(queue: queue)
        for bundleId in [MonitoredApp.chrome.rawValue, MonitoredApp.slack.rawValue] {
            var sent = 0
            for result in [sample, nil] {
                poller.poll(bundleId: bundleId, read: { result }) { _ in sent += 1 }
                queue.sync {}
            }
            XCTAssertEqual(sent, bundleId == MonitoredApp.chrome.rawValue ? 1 : 2)
        }
    }
}
