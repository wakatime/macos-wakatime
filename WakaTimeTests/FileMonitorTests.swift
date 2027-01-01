import XCTest
@testable import WakaTime

final class FileMonitorTests: XCTestCase {
    func testCannotWatchAFileWhoseDirectoryWasRemoved() {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("main.swift")
        XCTAssertNil(FileMonitor(filePath: path, queue: .main))
    }
}
