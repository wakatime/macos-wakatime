import XCTest
@testable import WakaTime

// App versions and the Xcode build state are written on the main thread (app activation, Accessibility callbacks)
// and read from the watcher's queues and the heartbeat sender (WAKA-46). Run with the Thread Sanitizer
// (`-enableThreadSanitizer YES`) to check for races; without it these only check the values.
final class WatcherStateTests: XCTestCase {
    private let app = NSRunningApplication.current

    func testAppVersionIsRecordedOnceAndReadable() {
        let watcher = Watcher(observingWorkspace: false)
        XCTAssertNil(watcher.getAppVersion(app))

        watcher.setAppVersion(app)
        let version = watcher.getAppVersion(app)
        XCTAssertNotNil(version)
        XCTAssertFalse(version?.contains(where: \.isWhitespace) ?? true)

        watcher.setAppVersion(app)
        XCTAssertEqual(watcher.getAppVersion(app), version)
    }

    func testConcurrentAppActivationsAndVersionLookups() {
        let watcher = Watcher(observingWorkspace: false)

        DispatchQueue.concurrentPerform(iterations: 200) { index in
            if index.isMultiple(of: 2) {
                watcher.setAppVersion(app)
            } else {
                _ = watcher.getAppVersion(app)
            }
        }

        XCTAssertNotNil(watcher.getAppVersion(app))
    }

    func testConcurrentBuildStateChangesAndReads() {
        let watcher = Watcher(observingWorkspace: false)

        DispatchQueue.concurrentPerform(iterations: 200) { index in
            if index.isMultiple(of: 2) {
                watcher.isBuilding = index.isMultiple(of: 4)
            } else {
                _ = watcher.isBuilding
            }
        }

        watcher.isBuilding = true
        XCTAssertTrue(watcher.isBuilding)
    }
}
