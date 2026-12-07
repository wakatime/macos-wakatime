import AppKit

// One stretch of an app being frontmost. Work queued for an app (a timer tick, an Xcode file event) carries the
// session it started in and is dropped once another session has begun, so it is never sent under the app that
// is frontmost by the time it runs (WAKA-34).
struct ForegroundSession: Equatable {
    let id: Int
    let app: NSRunningApplication
}

// Sessions begin on the main thread and are checked from the watcher's queues.
final class ForegroundSessions {
    private let lock = NSLock()
    private var nextId = 0
    private var currentSession: ForegroundSession?

    var current: ForegroundSession? {
        lock.lock()
        defer { lock.unlock() }
        return currentSession
    }

    @discardableResult
    func begin(_ app: NSRunningApplication) -> ForegroundSession {
        lock.lock()
        defer { lock.unlock() }
        nextId += 1
        let session = ForegroundSession(id: nextId, app: app)
        currentSession = session
        return session
    }

    func isCurrent(_ session: ForegroundSession) -> Bool {
        current == session
    }
}
