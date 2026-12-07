import Foundation
import os.log

class Logging {
    static let `default` = Logging()
    private var filePath: String?

    // log() runs on the main thread and the watcher's queues while Settings turns file logging on and off, so
    // filePath and the whole rotate/open/append step are guarded by one lock; otherwise writes interleave, and
    // the create-if-missing path could replace a file another thread just appended to (WAKA-109). A lock rather
    // than an async queue keeps deactivate immediate and needs no flushing; each write is one short append.
    private let lock = NSLock()
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    // The log file is appended to for as long as logging is on, so cap it: past this size it moves to
    // <file>.1 (replacing the previous one) and a new file starts. At most about twice this is kept.
    static let maxFileBytes: UInt64 = 5 * 1024 * 1024

    private let maxBytes: UInt64

    // Tests use their own instance with a small limit; the app only uses `default` (WAKA-109).
    init(maxFileBytes: UInt64 = Logging.maxFileBytes) {
        maxBytes = maxFileBytes
    }

    static func rotateIfNeeded(filePath: String, maxBytes: UInt64) {
        let fileManager = FileManager.default
        guard
            let size = (try? fileManager.attributesOfItem(atPath: filePath))?[.size] as? UInt64,
            size >= maxBytes
        else { return }

        let rotatedPath = filePath + ".1"
        try? fileManager.removeItem(atPath: rotatedPath)
        try? fileManager.moveItem(atPath: filePath, toPath: rotatedPath)
    }

    // Configures logging to also write to a file at the given path.
    func configure(filePath: String) {
        lock.lock()
        defer { lock.unlock() }
        self.filePath = filePath
    }

    func activateLoggingToFile() {
        let userHome = FileManager.default.homeDirectoryForCurrentUser.pathComponents
        let logFilePath = NSString.path(withComponents: userHome + [".wakatime", "macos-wakatime.log"])
        configure(filePath: logFilePath)
    }

    func deactivateLoggingToFile() {
        lock.lock()
        defer { lock.unlock() }
        filePath = nil
    }

    func log(_ message: String, type: OSLogType = .default) {
        os_log("%{public}@", log: .default, type: type, message)

        lock.lock()
        defer { lock.unlock() }

        if let filePath {
            let timestamp = dateFormatter.string(from: Date())
            let logMessage = "\(timestamp): \(message)\n"

            Self.rotateIfNeeded(filePath: filePath, maxBytes: maxBytes)

            // Attempt to append the log message to the log file
            if let fileHandle = FileHandle(forWritingAtPath: filePath) {
                fileHandle.seekToEndOfFile()
                if let data = logMessage.data(using: .utf8) {
                    fileHandle.write(data)
                }
                fileHandle.closeFile()
            } else {
                // If the file does not exist, create it
                try? logMessage.write(toFile: filePath, atomically: true, encoding: .utf8)
            }
        }
    }
}
