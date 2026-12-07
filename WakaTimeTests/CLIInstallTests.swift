import XCTest
@testable import WakaTime

// The installer used to delete the working CLI before unzipping its replacement. It now stages and checks the
// new binary first and swaps it in only when it is ready (WAKA-35).
final class CLIInstallTests: XCTestCase {
    private var directory: URL!
    private var cliDir: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("CLIInstallTests-\(UUID().uuidString)")
        cliDir = directory.appendingPathComponent("wakatime")
        try FileManager.default.createDirectory(at: cliDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private var binary: URL { cliDir.appendingPathComponent("wakatime-cli-darwin-arm64") }
    private var cliLink: URL { cliDir.appendingPathComponent("wakatime-cli") }

    // A zip holding a script that prints the given version, as the real CLI does for --version.
    private func makeZip(named name: String = "wakatime-cli-darwin-arm64", printing version: String) throws -> URL {
        let source = directory.appendingPathComponent("zip-src-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let script = source.appendingPathComponent(name)
        try "#!/bin/sh\necho \(version)\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let zip = directory.appendingPathComponent("cli-\(UUID().uuidString).zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-q", "-j", zip.path, script.path]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return zip
    }

    private func installWorkingCLI() throws {
        try "#!/bin/sh\necho v2.28.4\n".write(to: binary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        try FileManager.default.createSymbolicLink(atPath: cliLink.path, withDestinationPath: binary.path)
        XCTAssertEqual(Dependencies.cliVersionOutput(at: cliLink.path)?.trim(), "v2.28.4")
    }

    private func install(_ zip: URL) throws {
        try Dependencies.installCLI(fromZip: zip, into: cliDir, architecture: "arm64", expectedVersion: "2.28.4-waka.1")
    }

    private var stagingLeftovers: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: cliDir.path)) ?? []).filter { $0.hasPrefix(".") }
    }

    func testCleanInstallExposesThePinnedBinaryThroughTheLink() throws {
        try install(makeZip(printing: "v2.28.4-waka.1"))

        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: cliLink.path), binary.path)
        XCTAssertEqual(Dependencies.cliVersionOutput(at: cliLink.path)?.trim(), "v2.28.4-waka.1")
        XCTAssertEqual(stagingLeftovers, [])
    }

    func testUpgradeReplacesTheBinaryInPlace() throws {
        try installWorkingCLI()

        try install(makeZip(printing: "v2.28.4-waka.1"))

        XCTAssertEqual(Dependencies.cliVersionOutput(at: cliLink.path)?.trim(), "v2.28.4-waka.1")
        XCTAssertEqual(stagingLeftovers, [])
    }

    func testFailedExtractionKeepsTheWorkingCLI() throws {
        try installWorkingCLI()
        let corrupt = directory.appendingPathComponent("corrupt.zip")
        try Data("not a zip".utf8).write(to: corrupt)

        XCTAssertThrowsError(try install(corrupt))

        XCTAssertEqual(Dependencies.cliVersionOutput(at: cliLink.path)?.trim(), "v2.28.4")
        XCTAssertEqual(stagingLeftovers, [])
    }

    func testArchiveWithoutTheBinaryKeepsTheWorkingCLI() throws {
        try installWorkingCLI()

        XCTAssertThrowsError(try install(makeZip(named: "something-else", printing: "v2.28.4-waka.1")))

        XCTAssertEqual(Dependencies.cliVersionOutput(at: cliLink.path)?.trim(), "v2.28.4")
        XCTAssertEqual(stagingLeftovers, [])
    }

    func testBinaryReportingAnotherVersionIsNotInstalled() throws {
        try installWorkingCLI()

        XCTAssertThrowsError(try install(makeZip(printing: "v9.9.9")))

        XCTAssertEqual(Dependencies.cliVersionOutput(at: cliLink.path)?.trim(), "v2.28.4")
    }

    func testFailedCleanInstallLeavesNothingBehind() throws {
        XCTAssertThrowsError(try install(makeZip(printing: "v9.9.9")))

        XCTAssertFalse(FileManager.default.fileExists(atPath: binary.path))
        XCTAssertNil(try? FileManager.default.destinationOfSymbolicLink(atPath: cliLink.path))
        XCTAssertEqual(stagingLeftovers, [])
    }

    // The binary is swapped in before the link. A link step that fails afterwards (here: a directory where the
    // link goes, so rename(2) cannot replace it) must put the previous binary back (WAKA-93).
    func testFailedLinkStepRestoresThePreviousBinary() throws {
        try "#!/bin/sh\necho v2.28.4\n".write(to: binary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        try FileManager.default.createDirectory(at: cliLink, withIntermediateDirectories: false)

        XCTAssertThrowsError(try install(makeZip(printing: "v2.28.4-waka.1")))

        XCTAssertEqual(Dependencies.cliVersionOutput(at: binary.path)?.trim(), "v2.28.4")
        XCTAssertEqual(stagingLeftovers, [])
    }

    func testFailedLinkStepOnCleanInstallLeavesNoBinary() throws {
        try FileManager.default.createDirectory(at: cliLink, withIntermediateDirectories: false)

        XCTAssertThrowsError(try install(makeZip(printing: "v2.28.4-waka.1")))

        XCTAssertFalse(FileManager.default.fileExists(atPath: binary.path))
        XCTAssertEqual(stagingLeftovers, [])
    }

    func testCLIPathIsTheSharedLink() {
        XCTAssertEqual(Dependencies.cliPath, NSString.path(withComponents: ConfigFile.resourcesFolder + ["wakatime-cli"]))
    }
}
