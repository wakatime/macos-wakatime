import Foundation

// Says what happened to a heartbeat without saying what the activity was. The log may be written to
// ~/.wakatime/macos-wakatime.log, so it carries no file paths, window titles or URLs: only the app, entity type,
// category and whether it was a write (WAKA-108).
struct HeartbeatReport {
    let appName: String
    let entityType: EntityType
    let category: Category
    let isWrite: Bool

    var summary: String {
        "app \(appName), type \(entityType.rawValue), category \(category.rawValue)" + (isWrite ? ", write" : "")
    }

    var sending: String { "Sending heartbeat: \(summary)" }

    // Launches process and reports its outcome without waiting for it, so the calling queue is not held up.
    // Returns false when it could not be launched, meaning the heartbeat never reached wakatime-cli.
    // wakatime-cli's heartbeat exit codes don't reliably mean one thing yet (WAKA-92), so a non-zero exit is
    // reported by its code alone. Its stderr is not read: its messages can name the entity.
    func send(
        _ process: Process,
        log: @escaping (String) -> Void = { Logging.default.log($0) },
        completion: (() -> Void)? = nil
    ) -> Bool {
        let summary = summary
        process.terminationHandler = { process in
            if process.terminationReason == .uncaughtSignal {
                log("wakatime-cli heartbeat killed by signal \(process.terminationStatus): \(summary)")
            } else if process.terminationStatus != 0 {
                log("wakatime-cli heartbeat failed with code \(process.terminationStatus): \(summary)")
            }
            completion?()
        }

        log(sending)
        do {
            // Use WakaTime's custom execute() method to run the process. This will call Process.launch()
            // with ObjC exception bridging on macOS 12 or earlier and Process.run() on macOS 13 or newer.
            try process.execute()
        } catch {
            log("Failed to launch wakatime-cli for heartbeat: \(summary): \(error)")
            return false
        }
        return true
    }
}
