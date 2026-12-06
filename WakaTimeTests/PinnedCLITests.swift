import XCTest
@testable import WakaTime

// The app used to install whatever wakatime/wakatime-cli tagged as latest, every 4 hours, without a
// checksum. The fork pins one version and its SHA-256 instead (WAKA-17).
final class PinnedCLITests: XCTestCase {
    func testDownloadUrlIsThePinnedReleaseNotLatest() throws {
        let url = try XCTUnwrap(Dependencies.cliDownloadUrl(architecture: "arm64"))

        XCTAssertEqual(
            url.absoluteString,
            "https://github.com/wakatime/wakatime-cli/releases/download/v\(Dependencies.pinnedCLIVersion)/wakatime-cli-darwin-arm64.zip"
        )
    }

    func testEveryArchitectureHasAChecksum() {
        for arch in ["arm64", "amd64"] {
            XCTAssertEqual(Dependencies.pinnedCLISHA256[arch]?.count, 64, arch)
        }
    }

    func testInstallsWhenMissing() {
        XCTAssertTrue(Dependencies.needsCLIInstall(versionOutput: nil))
    }

    func testKeepsThePinnedVersion() {
        XCTAssertFalse(Dependencies.needsCLIInstall(versionOutput: "v\(Dependencies.pinnedCLIVersion)\n"))
    }

    func testReplacesAnyOtherVersion() {
        XCTAssertTrue(Dependencies.needsCLIInstall(versionOutput: "v2.27.0\n"))
        XCTAssertTrue(Dependencies.needsCLIInstall(versionOutput: "v2.99.0\n"))
        XCTAssertTrue(Dependencies.needsCLIInstall(versionOutput: "garbage"))
    }

    func testLeavesSourceBuildsAlone() {
        XCTAssertFalse(Dependencies.needsCLIInstall(versionOutput: "<local-build>\n"))
    }

    func testChecksumMatch() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("abc".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

        XCTAssertTrue(Dependencies.fileMatches(file, sha256: abc))
        XCTAssertTrue(Dependencies.fileMatches(file, sha256: abc.uppercased()))
        XCTAssertFalse(Dependencies.fileMatches(file, sha256: String(repeating: "0", count: 64)))
    }
}
