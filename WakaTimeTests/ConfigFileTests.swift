import XCTest
@testable import WakaTime

// ~/.wakatime.cfg is shared with wakatime-cli and every other plugin, so saving the API key must leave the
// rest of the file as it was (WAKA-37).
final class ConfigFileTests: XCTestCase {
    private let fixture = """
    # shared by every WakaTime plugin
    [settings]
    api_url = https://wakapi.example/api?token=a=b
    api_key = old-key

    ; ignore temporary files
    exclude =
        ^/tmp/

    [git]
    submodules_disabled = true

    """

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ConfigFileTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        try FileManager.default.removeItem(at: directory)
    }

    func testReadsValueContainingEqualsSign() {
        XCTAssertEqual(
            ConfigFile.value(in: fixture, section: "settings", key: "api_url"),
            "https://wakapi.example/api?token=a=b"
        )
        XCTAssertEqual(ConfigFile.value(in: fixture, section: "settings", key: "api_key"), "old-key")
        XCTAssertEqual(ConfigFile.value(in: fixture, section: "git", key: "submodules_disabled"), "true")
        XCTAssertNil(ConfigFile.value(in: fixture, section: "git", key: "api_key"))
    }

    func testUpdatingAKeyChangesOnlyThatLine() {
        let updated = ConfigFile.updating(fixture, section: "settings", key: "api_key", value: "new-key")

        XCTAssertEqual(updated, fixture.replacingOccurrences(of: "api_key = old-key", with: "api_key = new-key"))
    }

    func testRoundTripKeepsAValueWithEqualsSign() {
        let updated = ConfigFile.updating(fixture, section: "settings", key: "api_url", value: "https://x/api?a=b=c")

        XCTAssertEqual(ConfigFile.value(in: updated, section: "settings", key: "api_url"), "https://x/api?a=b=c")
        XCTAssertEqual(updated.components(separatedBy: "api_url").count, 2, "api_url must not be duplicated")
    }

    func testNewKeyGoesAfterTheSectionsLastSetting() {
        let updated = ConfigFile.updating(fixture, section: "git", key: "branch", value: "main")

        XCTAssertEqual(updated, fixture.replacingOccurrences(
            of: "submodules_disabled = true\n",
            with: "submodules_disabled = true\nbranch = main\n"
        ))
    }

    func testNewKeyInASectionFollowedByAnotherIsKeptInsideIt() {
        let updated = ConfigFile.updating(fixture, section: "settings", key: "debug", value: "true")

        XCTAssertEqual(updated, fixture.replacingOccurrences(of: "    ^/tmp/\n", with: "    ^/tmp/\ndebug = true\n"))
        XCTAssertEqual(ConfigFile.value(in: updated, section: "settings", key: "debug"), "true")
    }

    func testMissingSectionIsAppended() {
        let updated = ConfigFile.updating("[git]\nsubmodules_disabled = true\n", section: "settings", key: "api_key", value: "k")

        XCTAssertEqual(updated, "[git]\nsubmodules_disabled = true\n\n[settings]\napi_key = k\n")
    }

    func testEmptyFileGetsTheSection() {
        XCTAssertEqual(ConfigFile.updating("", section: "settings", key: "api_key", value: "k"), "[settings]\napi_key = k\n")
    }

    func testWindowsLineEndingsAreRead() {
        let contents = "[settings]\r\napi_key = k\r\n"
        XCTAssertEqual(ConfigFile.value(in: contents, section: "settings", key: "api_key"), "k")
    }

    func testSetSettingWritesTheUpdatedFile() throws {
        let file = directory.appendingPathComponent(".wakatime.cfg")
        try fixture.write(to: file, atomically: true, encoding: .utf8)

        XCTAssertTrue(ConfigFile.setSetting(section: "settings", key: "api_key", val: "new-key", file: file.path))
        XCTAssertEqual(
            try String(contentsOf: file, encoding: .utf8),
            fixture.replacingOccurrences(of: "api_key = old-key", with: "api_key = new-key")
        )
    }

    func testSetSettingCreatesAMissingFile() throws {
        let file = directory.appendingPathComponent(".wakatime.cfg")

        XCTAssertTrue(ConfigFile.setSetting(section: "settings", key: "api_key", val: "k", file: file.path))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "[settings]\napi_key = k\n")
    }

    func testFailedWriteLeavesThePreviousFile() throws {
        let file = directory.appendingPathComponent(".wakatime.cfg")
        try fixture.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)

        XCTAssertFalse(ConfigFile.setSetting(section: "settings", key: "api_key", val: "new-key", file: file.path))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), fixture)
    }

    func testUnreadableFileIsNotReplaced() throws {
        let file = directory.appendingPathComponent(".wakatime.cfg")
        let invalidUTF8 = Data([0x5B, 0x73, 0x5D, 0x0A, 0xFF, 0xFE, 0x0A])
        try invalidUTF8.write(to: file)

        XCTAssertFalse(ConfigFile.setSetting(section: "settings", key: "api_key", val: "k", file: file.path))
        XCTAssertEqual(try Data(contentsOf: file), invalidUTF8)
    }
}
