import XCTest
@testable import WakaTime

// T3 Code titles its window "<project> / <thread>" (WAKA-18).
final class T3CodeTitleParserTests: XCTestCase {
    func testReadsProjectBeforeTheThread() {
        XCTAssertEqual(T3CodeTitleParser.project(from: "task_manager / Investigate CON"), "task_manager")
        XCTAssertEqual(T3CodeTitleParser.project(from: "redmine-dashboard / Diagnose n8n Workflow Failure"), "redmine-dashboard")
    }

    func testKeepsSlashesInsideTheThread() {
        XCTAssertEqual(T3CodeTitleParser.project(from: "ansible / review a / b split"), "ansible")
    }

    func testNoProjectForThreadsOutsideAProject() {
        XCTAssertNil(T3CodeTitleParser.project(from: "No project / Look Up CON"))
    }

    func testNoProjectWithoutAThread() {
        for title in [nil, "", "T3 Code (Nightly)", " / Look Up CON", "task_manager /"] as [String?] {
            XCTAssertNil(T3CodeTitleParser.project(from: title), String(describing: title))
        }
    }

    func testRecognizesT3Code() {
        XCTAssertEqual(MonitoredApp(from: "com.t3tools.t3code"), .t3code)
    }
}
