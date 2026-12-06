import XCTest
@testable import WakaTime
// Category alone also names the Objective-C runtime type.
import enum WakaTime.Category

// Work queued for one foreground app must not be sent once another app is in front (WAKA-34).
final class ForegroundSessionTests: XCTestCase {
    private final class Sink: HeartbeatEventHandler {
        private let lock = NSLock()
        private var received: [(app: NSRunningApplication, entity: String, isWrite: Bool)] = []

        var events: [(app: NSRunningApplication, entity: String, isWrite: Bool)] {
            lock.lock()
            defer { lock.unlock() }
            return received
        }

        // swiftlint:disable:next function_parameter_count
        func handleHeartbeatEvent(
            app: NSRunningApplication,
            entity: String,
            entityType: EntityType,
            project: String?,
            language: String?,
            category: Category?,
            isWrite: Bool
        ) {
            lock.lock()
            received.append((app, entity, isWrite))
            lock.unlock()
        }
    }

    private let path = URL(fileURLWithPath: "/tmp/WakaTimeTests/main.swift")
    private let app = NSRunningApplication.current

    private func makeWatcher() -> (Watcher, Sink) {
        let watcher = Watcher(observingWorkspace: false)
        let sink = Sink()
        watcher.heartbeatEventHandler = sink
        return (watcher, sink)
    }

    func testSessionsEndWhenTheNextOneBegins() {
        let sessions = ForegroundSessions()
        let first = sessions.begin(app)
        XCTAssertTrue(sessions.isCurrent(first))

        let second = sessions.begin(app)
        XCTAssertFalse(sessions.isCurrent(first))
        XCTAssertTrue(sessions.isCurrent(second))
        XCTAssertEqual(sessions.current, second)
    }

    func testSaveInTheCurrentSessionIsSentForThatSessionsApp() {
        let (watcher, sink) = makeWatcher()
        let session = watcher.sessions.begin(app)

        watcher.handleNotificationEvent(path: path, isWrite: true, session: session)
        watcher.callbackQueue.sync {}

        XCTAssertEqual(sink.events.count, 1)
        XCTAssertEqual(sink.events.first?.app, app)
        XCTAssertEqual(sink.events.first?.entity, path.path)
        XCTAssertEqual(sink.events.first?.isWrite, true)
    }

    func testSaveFromAnEndedSessionIsDiscarded() {
        let (watcher, sink) = makeWatcher()
        let xcode = watcher.sessions.begin(app)
        watcher.sessions.begin(app)

        watcher.handleNotificationEvent(path: path, isWrite: true, session: xcode)
        watcher.callbackQueue.sync {}

        XCTAssertTrue(sink.events.isEmpty)
    }

    func testQueuedSaveIsDiscardedWhenTheAppSwitchesBeforeItRuns() {
        let (watcher, sink) = makeWatcher()
        let xcode = watcher.sessions.begin(app)

        watcher.callbackQueue.suspend()
        watcher.handleNotificationEvent(path: path, isWrite: true, session: xcode)
        watcher.sessions.begin(app)
        watcher.callbackQueue.resume()
        watcher.callbackQueue.sync {}

        XCTAssertTrue(sink.events.isEmpty)
    }

    func testNoSessionSendsNothing() {
        let (watcher, sink) = makeWatcher()

        watcher.handleNotificationEvent(path: path, isWrite: true)
        watcher.callbackQueue.sync {}

        XCTAssertTrue(sink.events.isEmpty)
    }
}
