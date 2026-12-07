import Foundation

// An app that is still launching can refuse an Accessibility observer, and nothing else retries for that
// foreground stretch, so its activity would go untracked until the user switches away and back. A failed setup
// is retried a few times after a delay, only while the same session is still in front (WAKA-88).
// Three retries 20 seconds apart cover a minute of launch; an app that still refuses after that is most likely
// one without Accessibility support or without the permission, and retrying forever would only fill the log.
struct ObserverSetupRetry {
    typealias Schedule = (TimeInterval, @escaping () -> Void) -> Void

    let delay: TimeInterval
    let maxRetries: Int
    private let schedule: Schedule

    // The observer is added to the current run loop, so retries run on the main thread like the first attempt.
    init(
        delay: TimeInterval = 20,
        maxRetries: Int = 3,
        schedule: @escaping Schedule = { DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1) }
    ) {
        self.delay = delay
        self.maxRetries = maxRetries
        self.schedule = schedule
    }

    // attempt is the number of the attempt that failed, 0 for the first. retry gets the session and the next
    // attempt number. Returns false once the retries are used up.
    @discardableResult
    func failed(
        attempt: Int,
        session: ForegroundSession,
        sessions: ForegroundSessions,
        retry: @escaping (ForegroundSession, Int) -> Void
    ) -> Bool {
        guard attempt < maxRetries else { return false }

        schedule(delay) {
            guard sessions.isCurrent(session) else { return }

            retry(session, attempt + 1)
        }
        return true
    }
}

// Rechecks the Accessibility permission, without prompting, at most once a minute after a failed observer setup
// (WAKA-88).
struct A11yPermissionRecheck {
    private(set) var lastChecked: Date
    let interval: TimeInterval = 60

    // Records the check when it is due, so the caller makes it.
    mutating func shouldCheck(at now: Date = Date()) -> Bool {
        guard now.timeIntervalSince(lastChecked) >= interval else { return false }

        lastChecked = now
        return true
    }
}
