import CryptoKit
import Foundation

// swiftlint:disable force_unwrapping
class Dependencies {
    public static var twelveHours = 43200

    // wakatime-cli is pinned instead of following upstream's latest release, so a new upstream version
    // can't change what gets sent where until we've looked at it (WAKA-17). It comes from our fork, which
    // carries fixes upstream doesn't have yet (WAKA-22). To move to another version, change the version
    // and checksums to that release's values (checksums_sha256.txt on the GitHub release).
    static let pinnedCLIRepository = "buluma/wakatime-cli"
    static let pinnedCLIVersion = "2.28.4-waka.4"
    static let pinnedCLISHA256 = [
        "arm64": "be7c7a7fc9406ef8b1d9454b8829d508ec692fd4601effa3c76a80c14cdbbfbd",
        "amd64": "88062152b873a69f62e2cd192f70c1365214502288e3df0502d9b6dc459ddba2",
    ]

    public static func installDependencies() {
        Task {
            if needsCLIInstall(versionOutput: installedCLIVersionOutput()) {
                downloadCLI()
            }
        }
    }

    static func cliDownloadUrl(architecture: String) -> URL? {
        let release = "https://github.com/\(pinnedCLIRepository)/releases/download/v\(pinnedCLIVersion)"
        return URL(string: "\(release)/wakatime-cli-darwin-\(architecture).zip")
    }

    // versionOutput is what `wakatime-cli --version` printed, nil when there is no CLI to run.
    static func needsCLIInstall(versionOutput: String?) -> Bool {
        guard let output = versionOutput?.trim() else { return true }

        // disable updating wakatime-cli when it was built from source
        if output == "<local-build>" { return false }
        return output != "v" + pinnedCLIVersion
    }

    static func fileMatches(_ file: URL, sha256 expected: String) -> Bool {
        guard let data = try? Data(contentsOf: file) else { return false }
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return actual == expected.lowercased()
    }

    public static var isLocalDevBuild: Bool {
        Bundle.main.version == "local-build"
    }

    // Ask the server the key belongs to ([settings] api_url, WakaTime only when unset), with the key in
    // a header: it used to go to api.wakatime.com in the URL whatever server was configured.
    static func userAgentsRequest(apiUrl: String?, apiKey: String) -> URLRequest? {
        var base = apiUrl?.trimmingCharacters(in: .whitespaces) ?? ""
        if base.isEmpty { base = "https://api.wakatime.com/api/v1" }
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + "/users/current/user_agents") else { return nil }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringCacheData)
        request.setValue("Basic " + Data(apiKey.utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        return request
    }

    // Failed covers anything that kept the answer from being read, so the caller can retry sooner (WAKA-110).
    public static func recentBrowserExtension() async -> BrowserExtensionCheck.Outcome {
        guard
            let apiKey = ConfigFile.getSetting(section: "settings", key: "api_key"),
            !apiKey.isEmpty,
            let request = userAgentsRequest(
                apiUrl: ConfigFile.getSetting(section: "settings", key: "api_url"),
                apiKey: apiKey
            )
        else { return .none }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard
                let httpResponse = response as? HTTPURLResponse,
                httpResponse.statusCode == 200
            else { return .failed }

            struct Resp: Decodable {
                let data: [UserAgent]
            }
            struct UserAgent: Decodable {
                let isBrowserExtension: Bool
                let editor: String?
                let lastSeenAt: String?
                enum CodingKeys: String, CodingKey {
                    case isBrowserExtension = "is_browser_extension"
                    case editor
                    case lastSeenAt = "last_seen_at"
                }
            }

            let release = try JSONDecoder().decode(Resp.self, from: data)
            let now = Date()
            for agent in release.data {
                guard
                    agent.isBrowserExtension,
                    let editor = agent.editor,
                    !editor.isEmpty,
                    let lastSeenAt = agent.lastSeenAt
                else { continue }

                let isoDateFormatter = ISO8601DateFormatter()
                isoDateFormatter.timeZone = TimeZone(secondsFromGMT: 0)
                isoDateFormatter.formatOptions = [.withInternetDateTime]
                if let lastSeen = isoDateFormatter.date(from: lastSeenAt) {
                    if Int(now.timeIntervalSince(lastSeen)) > twelveHours {
                        break
                    }
                }

                return .found(editor)
            }
        } catch {
            Logging.default.log("Request error checking for conflicting browser extension: \(error)")
            return .failed
        }
        return .none
    }

    // ~/.wakatime/wakatime-cli: the link the installer points at the current binary, and what heartbeats and
    // Today run. The installer only ever replaces what it points to in one step (WAKA-35).
    static var cliPath: String {
        NSString.path(withComponents: ConfigFile.resourcesFolder + ["wakatime-cli"])
    }

    private static func installedCLIVersionOutput() -> String? {
        guard FileManager.default.fileExists(atPath: cliPath) else { return nil }

        return cliVersionOutput(at: cliPath)
    }

    // What `<path> --version` prints, nil when it cannot be run.
    static func cliVersionOutput(at path: String) -> String? {
        let outputPipe = Pipe()
        let process = Process()
        process.launchPath = path
        process.arguments = ["--version"]
        process.standardOutput = outputPipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.execute()
        } catch {
            // Error running CLI process
            return nil
        }
        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: outputData, as: UTF8.self)
    }

    enum CLIInstallError: Error {
        case extractionFailed(status: Int32)
        case missingBinary(String)
        case wrongVersion(String?)
        case replaceFailed(path: String, errno: Int32)
    }

    // Installs the CLI from a verified release zip without ever removing the working one first: the archive is
    // unpacked into a staging folder next to the CLI, the binary is run to check its version, and only then is
    // it renamed over wakatime-cli-darwin-<arch> and the wakatime-cli link pointed at it. rename(2) replaces a
    // path in one step, so anything running the CLI meanwhile finds the old binary or the new one, never a
    // missing or half-written file. Any failure leaves the previous install as it was (WAKA-35), including one
    // pointing the link after the binary was already replaced: the previous binary is put back (WAKA-93).
    static func installCLI(fromZip zip: URL, into dir: URL, architecture: String, expectedVersion: String = pinnedCLIVersion) throws {
        let fileManager = FileManager.default
        let staging = dir.appendingPathComponent(".wakatime-cli-staging-\(UUID().uuidString)")
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fileManager.removeItem(at: staging) }

        let unzip = Process()
        unzip.launchPath = "/usr/bin/unzip"
        unzip.arguments = ["-q", zip.path, "-d", staging.path]
        unzip.standardOutput = FileHandle.nullDevice
        unzip.standardError = FileHandle.nullDevice
        try unzip.execute()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else { throw CLIInstallError.extractionFailed(status: unzip.terminationStatus) }

        let name = "wakatime-cli-darwin-\(architecture)"
        let staged = staging.appendingPathComponent(name)
        guard fileManager.isExecutableFile(atPath: staged.path) else { throw CLIInstallError.missingBinary(name) }

        let version = cliVersionOutput(at: staged.path)?.trim()
        guard version == "v" + expectedVersion else { throw CLIInstallError.wrongVersion(version) }

        let binary = dir.appendingPathComponent(name)
        // The binary is swapped in before the link, so a link step that fails afterwards must undo it. A hard
        // link keeps the previous binary in the staging folder without taking it off its path, so restoring it
        // is one more rename(2) and the path is never missing, even while undoing (WAKA-93).
        let previous = staging.appendingPathComponent("previous-\(name)")
        let hasPrevious = link(binary.path, previous.path) == 0
        guard hasPrevious || errno == ENOENT else { throw CLIInstallError.replaceFailed(path: binary.path, errno: errno) }
        try replace(binary, with: staged)

        do {
            try pointLink(in: dir, at: binary)
        } catch {
            if hasPrevious {
                try? replace(binary, with: previous)
            } else {
                try? fileManager.removeItem(at: binary)
            }
            throw error
        }
    }

    private static func pointLink(in dir: URL, at binary: URL) throws {
        let fileManager = FileManager.default
        let link = dir.appendingPathComponent("wakatime-cli")
        guard (try? fileManager.destinationOfSymbolicLink(atPath: link.path)) != binary.path else { return }

        let newLink = dir.appendingPathComponent(".wakatime-cli-link-\(UUID().uuidString)")
        try fileManager.createSymbolicLink(atPath: newLink.path, withDestinationPath: binary.path)
        do {
            try replace(link, with: newLink)
        } catch {
            try? fileManager.removeItem(at: newLink)
            throw error
        }
    }

    private static func replace(_ destination: URL, with source: URL) throws {
        guard rename(source.path, destination.path) == 0 else {
            throw CLIInstallError.replaceFailed(path: destination.path, errno: errno)
        }
    }

    private static func downloadCLI() {
        let dir = NSString.path(withComponents: ConfigFile.resourcesFolder)
        if !FileManager.default.fileExists(atPath: dir) {
            do {
                try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: nil)
            } catch {
                Logging.default.log(error.localizedDescription)
            }
        }

        let arch = architecture()
        guard let url = cliDownloadUrl(architecture: arch), let checksum = pinnedCLISHA256[arch] else {
            Logging.default.log("No pinned wakatime-cli download for \(arch)")
            return
        }
        let zipFile = NSString.path(withComponents: ConfigFile.resourcesFolder + ["wakatime-cli.zip"])

        // Earlier versions downloaded to wakatime-cli.zip; remove any copy one left behind.
        if FileManager.default.fileExists(atPath: zipFile) {
            do {
                try FileManager.default.removeItem(atPath: zipFile)
            } catch {
                Logging.default.log(error.localizedDescription)
                return
            }
        }

        URLSession.shared.downloadTask(with: URLRequest(url: url)) { fileUrl, _, error in
            guard let fileUrl else {
                Logging.default.log("wakatime-cli download failed: \(error?.localizedDescription ?? "no file")")
                return
            }
            guard fileMatches(fileUrl, sha256: checksum) else {
                Logging.default.log("wakatime-cli download does not match the pinned v\(pinnedCLIVersion) checksum; not installing it")
                return
            }

            do {
                try installCLI(fromZip: fileUrl, into: URL(fileURLWithPath: dir), architecture: arch)
                Logging.default.log("Installed wakatime-cli v\(pinnedCLIVersion)")
            } catch {
                Logging.default.log("wakatime-cli v\(pinnedCLIVersion) not installed, keeping the current one: \(error)")
            }
        }.resume()
    }

    private static func architecture() -> String {
        var systeminfo = utsname()
        uname(&systeminfo)
        let machine = withUnsafeBytes(of: &systeminfo.machine) {bufPtr -> String in
            let data = Data(bufPtr)
            if let lastIndex = data.lastIndex(where: { $0 != 0 }) {
                return String(data: data[0...lastIndex], encoding: .isoLatin1)!
            } else {
                return String(data: data, encoding: .isoLatin1)!
            }
        }
        if machine == "x86_64" {
            return "amd64"
        }
        return "arm64"
    }
}
// swiftlint:enable force_unwrapping
