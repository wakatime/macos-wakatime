import Foundation

// Keeps the Today status bar text fresh without blocking whoever asks for it. App activation asks on the main
// thread and every heartbeat asks from the watcher's queue; running wakatime-cli inline stalled the menu bar and
// the watcher until the API answered. Now the run happens on `queue`, at most one at a time, and callers asking
// while it runs get the last good text straight away (WAKA-107).
//
// fetch returns nil when the run failed (the CLI could not start or exited non-zero, which is how it reports
// API errors). The last good text then stays up, instead of the status bar going blank, and the next try comes
// after retrySeconds rather than the full cacheSeconds. A run that succeeds with empty output is shown as is.
final class TodayRefresher {
    static let cacheSeconds = 120
    static let retrySeconds = 30

    private let lock = NSLock()
    private let queue: DispatchQueue
    private let now: () -> Int
    private let fetch: () -> String?

    private var text = ""
    private var nextFetchTime = 0
    private var isFetching = false

    init(
        queue: DispatchQueue = DispatchQueue(label: "WakaTime.TodayRefresher", qos: .utility),
        now: @escaping () -> Int = { Int(Date().timeIntervalSince1970) },
        fetch: @escaping () -> String?
    ) {
        self.queue = queue
        self.now = now
        self.fetch = fetch
    }

    // Never blocks. completion gets the cached text right away when it is fresh or a run is already going,
    // otherwise the result of the run this call starts, on `queue`.
    func refresh(completion: @escaping (String) -> Void) {
        lock.lock()
        guard !isFetching && nextFetchTime <= now() else {
            let cached = text
            lock.unlock()
            completion(cached)
            return
        }

        isFetching = true
        lock.unlock()

        queue.async {
            let result = self.fetch()

            self.lock.lock()
            if let result = result {
                self.text = result
                self.nextFetchTime = self.now() + Self.cacheSeconds
            } else {
                self.nextFetchTime = self.now() + Self.retrySeconds
            }
            self.isFetching = false
            let current = self.text
            self.lock.unlock()

            completion(current)
        }
    }
}
