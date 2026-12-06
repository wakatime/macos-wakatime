import XCTest
@testable import WakaTime

// macos-wakatime.log grew without limit while logging was on (WAKA-21).
final class LogRotationTests: XCTestCase {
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

    private func write(_ text: String, to path: String) throws {
        try text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    private func read(_ path: String) -> String? {
        try? String(contentsOfFile: path, encoding: .utf8)
    }

    func testKeepsFileBelowLimit() throws {
        try write("12345", to: log)

        Logging.rotateIfNeeded(filePath: log, maxBytes: 10)

        XCTAssertEqual(read(log), "12345")
        XCTAssertFalse(FileManager.default.fileExists(atPath: rotated))
    }

    func testRotatesAtLimit() throws {
        try write("1234567890", to: log)

        Logging.rotateIfNeeded(filePath: log, maxBytes: 10)

        XCTAssertFalse(FileManager.default.fileExists(atPath: log))
        XCTAssertEqual(read(rotated), "1234567890")
    }

    func testReplacesOlderRotatedFile() throws {
        try write("old", to: rotated)
        try write("newer than limit", to: log)

        Logging.rotateIfNeeded(filePath: log, maxBytes: 10)

        XCTAssertEqual(read(rotated), "newer than limit")
        XCTAssertFalse(FileManager.default.fileExists(atPath: log))
    }

    func testMissingFileIsFine() {
        Logging.rotateIfNeeded(filePath: log, maxBytes: 10)

        XCTAssertFalse(FileManager.default.fileExists(atPath: log))
        XCTAssertFalse(FileManager.default.fileExists(atPath: rotated))
    }
}
