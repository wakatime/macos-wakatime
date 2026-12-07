import Foundation

// Decides whether activity becomes a heartbeat: always for a write, a new entity or a category change, otherwise
// at most once every two minutes. Activity arrives from the watcher's queue and from Accessibility callbacks on
// the main thread, so the decision and the record of what was sent happen under one lock; checked and updated
// separately, two threads could both send the same activity (WAKA-34).
final class HeartbeatThrottle {
    private struct Sent: Equatable {
        var entity = ""
        var time = 0
        var category = Category.coding
    }

    private let lock = NSLock()
    private var last = Sent()
    // What last replaced, so a heartbeat that fails to launch can be taken back (WAKA-108).
    private var previous: Sent?

    // prepare runs only for activity worth sending, still under the lock. Returning nil drops the activity
    // without recording it, so it does not hold back the next heartbeat.
    func claim<Prepared>(
        entity: String,
        time: Int,
        isWrite: Bool,
        category: Category,
        prepare: () -> Prepared?
    ) -> Prepared? {
        lock.lock()
        defer { lock.unlock() }

        guard
            shouldSend(entity: entity, time: time, isWrite: isWrite, category: category),
            let prepared = prepare()
        else { return nil }

        previous = last
        last = Sent(entity: entity, time: time, category: category)
        return prepared
    }

    // Takes back a claimed heartbeat that never reached wakatime-cli, so it does not hold back the next one
    // (WAKA-108). A newer claim made in the meantime is kept. Only one claim can be rolled back; past that,
    // the record is forgotten, which may let the next heartbeat through early but never holds one back.
    func release(entity: String, time: Int, category: Category) {
        lock.lock()
        defer { lock.unlock() }

        guard last == Sent(entity: entity, time: time, category: category) else { return }

        last = previous ?? Sent()
        previous = nil
    }

    private func shouldSend(entity: String, time: Int, isWrite: Bool, category: Category) -> Bool {
        if isWrite { return true }
        if category != last.category { return true }
        if !entity.isEmpty && entity != last.entity { return true }
        if last.time + 120 < time { return true }

        return false
    }
}
