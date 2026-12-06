import CryptoKit
import Foundation

// swiftlint:disable force_unwrapping
// swiftlint:disable force_try
class Dependencies {
    public static var twelveHours = 43200

    // wakatime-cli is pinned instead of following upstream's latest release, so a new upstream version
    // can't change what gets sent where until we've looked at it (WAKA-17). It comes from our fork, which
    // carries fixes upstream doesn't have yet (WAKA-22). To move to another version, change the version
    // and checksums to that release's values (checksums_sha256.txt on the GitHub release).
    static let pinnedCLIRepository = "buluma/wakatime-cli"
    static let pinnedCLIVersion = "2.28.4-waka.1"
    static let pinnedCLISHA256 = [
        "arm64": "9cea276a974f280be2efd17b0b4c9f287ff988dcceb4447b8ac139293418dfa1",
        "amd64": "e1183f17ec67420ac9f56f640fa6863f9efb32936ef50d8225067c65d000a5a1",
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

    public static func recentBrowserExtension() async -> String? {
        guard
            let apiKey = ConfigFile.getSetting(section: "settings", key: "api_key"),
            !apiKey.isEmpty,
            let request = userAgentsRequest(
                apiUrl: ConfigFile.getSetting(section: "settings", key: "api_url"),
                apiKey: apiKey
            )
        else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard
                let httpResponse = response as? HTTPURLResponse,
                httpResponse.statusCode == 200
            else { return nil }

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

                return agent.editor
            }
        } catch {
            Logging.default.log("Request error checking for conflicting browser extension: \(error)")
            return nil
        }
        return nil
    }

    private static func installedCLIVersionOutput() -> String? {
        let cli = NSString.path(
            withComponents: ConfigFile.resourcesFolder + ["wakatime-cli"]
        )
        guard FileManager.default.fileExists(atPath: cli) else { return nil }

        let outputPipe = Pipe()
        let process = Process()
        process.launchPath = cli
        process.arguments = ["--version"]
        process.standardOutput = outputPipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            // Error running CLI process
            return nil
        }
        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        return String(decoding: outputData, as: UTF8.self)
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
        let cli = NSString.path(withComponents: ConfigFile.resourcesFolder + ["wakatime-cli"])
        let cliReal = NSString.path(withComponents: ConfigFile.resourcesFolder + ["wakatime-cli-darwin-\(architecture())"])

        if FileManager.default.fileExists(atPath: zipFile) {
            do {
                try FileManager.default.removeItem(atPath: zipFile)
            } catch {
                Logging.default.log(error.localizedDescription)
                return
            }
        }

        URLSession.shared.downloadTask(with: URLRequest(url: url)) { fileUrl, _, _ in
            guard let fileUrl else { return }
            guard fileMatches(fileUrl, sha256: checksum) else {
                Logging.default.log("wakatime-cli download does not match the pinned v\(pinnedCLIVersion) checksum; not installing it")
                return
            }

            do {
                // download wakatime-cli.zip
                try FileManager.default.moveItem(at: fileUrl, to: URL(fileURLWithPath: zipFile))

                if FileManager.default.fileExists(atPath: cliReal) {
                    do {
                        try FileManager.default.removeItem(atPath: cliReal)
                    } catch {
                        Logging.default.log(error.localizedDescription)
                        return
                    }
                }

                // unzip wakatime-cli.zip
                let process = Process()
                process.launchPath = "/usr/bin/unzip"
                process.arguments = [zipFile, "-d", dir]
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                process.launch()
                process.waitUntilExit()

                // cleanup wakatime-cli.zip
                try! FileManager.default.removeItem(atPath: zipFile)

                // create ~/.wakatime/wakatime-cli symlink
                do {
                    try FileManager.default.removeItem(atPath: cli)
                } catch { }
                try! FileManager.default.createSymbolicLink(atPath: cli, withDestinationPath: cliReal)

            } catch {
                Logging.default.log(error.localizedDescription)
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
// swiftlint:enable force_try
