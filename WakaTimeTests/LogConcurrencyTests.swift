import XCTest
@testable import WakaTime

// The app logs from the main thread and the watcher's queues while Settings turns file logging on and off;
// rotating, opening and appending to the file interleaved and lost or tore lines (WAKA-109). Run with the
// Thread Sanitizer (`-enableThreadSanitizer YES`) to also check the logger's state for races.
final class LogConcurrencyTests: XCTestCase {
    private var dir: URL!
    private var log: String { dir.appendingPathComponent("app.log").path }
    private var rotated: String { log + ".1" }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func lines(_ path: String) -> [String] {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }

        XCTAssertTrue(text.isEmpty || text.hasSuffix("\n"), "\(path) ends in a partial line")
        return text.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map(String.init)
    }

    // "<timestamp>: t<thread>-<index>-<padding>" with fixed-width numbers, so every line is the same length.
    private func message(thread: Int, index: Int) -> String {
        String(format: "t%02d-%04d-", thread, index) + String(repeating: "x", count: 40)
    }

    func testConcurrentWritesAcrossRotationKeepWholeLines() throws {
        let threads = 16
        let perThread = 200
        let total = threads * perThread
        let maxBytes: UInt64 = 4096
        let logger = Logging(maxFileBytes: maxBytes)
        logger.configure(filePath: log)

        DispatchQueue.concurrentPerform(iterations: threads) { thread in
            for index in 0..<perThread {
                logger.log(message(thread: thread, index: index))
            }
        }

        let older = lines(rotated)
        let current = lines(log)
        let kept = older + current
        let pattern = try NSRegularExpression(pattern: #"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3}: t(\d{2})-(\d{4})-x{40}$"#)
        var keptByThread: [Int: [Int]] = [:]
        for line in kept {
            let range = NSRange(line.startIndex..., in: line)
            guard
                let match = pattern.firstMatch(in: line, range: range),
                let thread = Range(match.range(at: 1), in: line).flatMap({ Int(line[$0]) }),
                let index = Range(match.range(at: 2), in: line).flatMap({ Int(line[$0]) })
            else {
                XCTFail("torn or malformed line: \(line)")
                continue
            }

            keptByThread[thread, default: []].append(index)
        }
        XCTAssertEqual(Set(kept).count, kept.count, "duplicated lines")

        // Rotation happens before a write once the file has reached maxBytes, so with equal-length lines every
        // rotated generation holds exactly `perFile` lines, and the current file the 1...perFile written since.
        // Older generations are dropped, so only these two can be counted.
        let lineBytes = try XCTUnwrap(kept.first).utf8.count + 1
        let perFile = (Int(maxBytes) + lineBytes - 1) / lineBytes
        XCTAssertGreaterThan(total, 2 * perFile, "test must cross the rotation boundary more than once")
        XCTAssertEqual(older.count, perFile)
        XCTAssertEqual(current.count, (total - 1) % perFile + 1)

        // The kept lines are the last ones written, so each thread's kept lines are its last ones, in order.
        for (thread, indexes) in keptByThread {
            let expected = Array((perThread - indexes.count)..<perThread)
            XCTAssertEqual(indexes, expected, "thread \(thread) lost or reordered lines")
        }
    }

    func testConcurrentReconfigurationWhileLogging() {
        let logger = Logging(maxFileBytes: 1024)
        let other = dir.appendingPathComponent("other.log").path

        DispatchQueue.concurrentPerform(iterations: 400) { index in
            switch index % 4 {
            case 0: logger.configure(filePath: log)
            case 1: logger.configure(filePath: other)
            case 2: logger.deactivateLoggingToFile()
            default: logger.log(message(thread: 0, index: index))
            }
        }

        for path in [log, rotated, other, other + ".1"] {
            for line in lines(path) {
                XCTAssertTrue(line.hasSuffix(String(repeating: "x", count: 40)), "torn line in \(path): \(line)")
            }
        }
    }

    func testNothingIsWrittenAfterDeactivating() {
        let logger = Logging(maxFileBytes: 1024)
        logger.configure(filePath: log)
        logger.log("before")
        logger.deactivateLoggingToFile()
        logger.log("after")

        XCTAssertEqual(lines(log).count, 1)
        XCTAssertTrue(lines(log).first?.hasSuffix(": before") ?? false)
    }
}
