import Foundation

// Decides when to ask the server whether a WakaTime browser extension is also tracking browsing. Only a found
// extension used to hold off the next check, so a negative answer or a failed request sent another request on
// every Today refresh, and those could overlap (WAKA-110). Now every answer sets when the next request may go,
// and only one runs at a time:
// - found: warn, then wait twelve hours, as before.
// - none: check again after an hour, so a newly installed extension is still warned about the same day while a
//   user without one costs 24 small requests a day at most, not one every two minutes.
// - failed (offline, server error, bad response): retry after fifteen minutes, sooner than a negative answer
//   because nothing was learned, but well past the two-minute Today refresh.
final class BrowserExtensionCheck {
    enum Outcome: Equatable {
        case found(String)
        case none
        case failed
    }

    static let noneRecheckSeconds = 3_600
    static let failedRetrySeconds = 900

    private let lock = NSLock()
    private let now: () -> Int
    private let detect: () async -> Outcome

    private var nextCheckTime = 0
    private var isChecking = false

    init(
        now: @escaping () -> Int = { Int(Date().timeIntervalSince1970) },
        detect: @escaping () async -> Outcome = { await Dependencies.recentBrowserExtension() }
    ) {
        self.now = now
        self.detect = detect
    }

    // Starts a check when one is due and none is running, calling warn with the browser when an extension is
    // found; nil otherwise. The task is returned for tests to wait on.
    @discardableResult
    func checkIfDue(warn: @escaping (String) -> Void) -> Task<Void, Never>? {
        lock.lock()
        guard !isChecking && nextCheckTime <= now() else {
            lock.unlock()
            return nil
        }

        isChecking = true
        lock.unlock()

        return Task {
            let outcome = await detect()
            finish(outcome)

            if case .found(let browser) = outcome {
                warn(browser)
            }
        }
    }

    private func finish(_ outcome: Outcome) {
        lock.lock()
        defer { lock.unlock() }

        switch outcome {
            case .found:
                nextCheckTime = now() + Dependencies.twelveHours
            case .none:
                nextCheckTime = now() + Self.noneRecheckSeconds
            case .failed:
                nextCheckTime = now() + Self.failedRetrySeconds
        }
        isChecking = false
    }
}
