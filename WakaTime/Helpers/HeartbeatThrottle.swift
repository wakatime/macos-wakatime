import Foundation

// Decides whether activity becomes a heartbeat: always for a write, a new entity or a category change, otherwise
// at most once every two minutes. Activity arrives from the watcher's queue and from Accessibility callbacks on
// the main thread, so the decision and the record of what was sent happen under one lock; checked and updated
// separately, two threads could both send the same activity (WAKA-34).
final class HeartbeatThrottle {
    private let lock = NSLock()
    private var lastEntity = ""
    private var lastTime = 0
    private var lastCategory = Category.coding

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

        lastEntity = entity
        lastTime = time
        lastCategory = category
        return prepared
    }

    private func shouldSend(entity: String, time: Int, isWrite: Bool, category: Category) -> Bool {
        if isWrite { return true }
        if category != lastCategory { return true }
        if !entity.isEmpty && entity != lastEntity { return true }
        if lastTime + 120 < time { return true }

        return false
    }
}
