import XCTest
@testable import WakaTime
// Category alone also names the Objective-C runtime type.
import enum WakaTime.Category

// The heartbeat log is written to ~/.wakatime/macos-wakatime.log when file logging is on, so it must say what
// happened to a heartbeat without the activity itself: no file paths, window titles or URLs (WAKA-108).
final class HeartbeatReportTests: XCTestCase {
    private let entity = "/Users/someone/secret-project/Plans.swift"
    private let report = HeartbeatReport(appName: "Xcode", entityType: .file, category: .coding, isWrite: true)

    private func send(_ launchPath: String, report: HeartbeatReport? = nil) -> (launched: Bool, messages: [String]) {
        let finished = expectation(description: "process finished")
        let lock = NSLock()
        var messages: [String] = []

        let process = Process()
        process.launchPath = launchPath
        process.arguments = ["--entity", entity]
        let launched = (report ?? self.report).send(process, log: { message in
            lock.lock()
            messages.append(message)
            lock.unlock()
        }, completion: { finished.fulfill() })
        if !launched { finished.fulfill() }
        wait(for: [finished], timeout: 10)

        lock.lock()
        defer { lock.unlock() }
        return (launched, messages)
    }

    func testSendingNamesTheHeartbeatWithoutItsEntity() {
        XCTAssertEqual(report.sending, "Sending heartbeat: app Xcode, type file, category coding, write")

        let browsing = HeartbeatReport(appName: "Safari", entityType: .url, category: .codereviewing, isWrite: false)
        XCTAssertEqual(browsing.sending, "Sending heartbeat: app Safari, type url, category code reviewing")
    }

    func testSuccessfulExitIsNotLoggedAgain() {
        let result = send("/usr/bin/true")

        XCTAssertTrue(result.launched)
        XCTAssertEqual(result.messages, [report.sending])
    }

    // wakatime-cli's heartbeat exit codes don't reliably mean one thing yet (WAKA-92), so only the code is
    // reported.
    func testNonZeroExitIsReportedWithItsCode() {
        let result = send("/usr/bin/false")

        XCTAssertTrue(result.launched)
        XCTAssertEqual(result.messages, [
            report.sending,
            "wakatime-cli heartbeat failed with code 1: app Xcode, type file, category coding, write",
        ])
    }

    func testLaunchFailureIsReported() {
        let result = send("/nonexistent/wakatime-cli")

        XCTAssertFalse(result.launched)
        XCTAssertEqual(result.messages.count, 2)
        XCTAssertEqual(result.messages.first, report.sending)
        XCTAssertTrue(
            result.messages.last?.hasPrefix("Failed to launch wakatime-cli for heartbeat: app Xcode,") == true,
            result.messages.last ?? ""
        )
    }

    func testNoMessageContainsTheEntity() {
        for launchPath in ["/usr/bin/true", "/usr/bin/false", "/nonexistent/wakatime-cli"] {
            for message in send(launchPath).messages {
                XCTAssertFalse(message.contains("secret-project"), message)
                XCTAssertFalse(message.contains("Plans.swift"), message)
            }
        }
    }
}
