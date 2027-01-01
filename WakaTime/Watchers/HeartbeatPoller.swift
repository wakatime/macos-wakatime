import Foundation

final class HeartbeatPoller {
    private let queue: DispatchQueue
    private let lock = NSLock()
    private var current: UUID?
    private var lastValid = [String: HeartbeatData]()

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    // Timer ticks and app switches run on the main thread. The potentially
    // slow accessibility read and the fallback cache stay on the serial queue.
    func poll(bundleId: String, read: @escaping () -> HeartbeatData?, send: @escaping (HeartbeatData) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard current == nil else { return }

        let id = UUID()
        current = id
        queue.async { [weak self] in
            guard let self, self.lock.withLock({ self.current == id }) else { return }

            let result = read()
            let heartbeat = self.lock.withLock { () -> HeartbeatData? in
                guard self.current == id else { return nil }

                // A missing browser result can mean the current site was filtered.
                if MonitoringManager.isAppBrowser(for: bundleId) { return result }
                if let result { self.lastValid[bundleId] = result }
                return self.lastValid[bundleId]
            }

            if let heartbeat { send(heartbeat) }
            self.lock.withLock {
                if self.current == id { self.current = nil }
            }
        }
    }

    func cancel() {
        lock.withLock { current = nil }
    }
}
