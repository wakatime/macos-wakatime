import Foundation

// Ghostty, cmux and Alacritty usually show the shell's working folder as the window title
// ("~/code/api", "…/Documents/GitHub/api", sometimes behind a "🔔 "). The project is the git repo
// that folder is in, named like wakatime-cli names repos; failing that, the folder right under a
// GitHub/ folder, which also covers paths on other machines over SSH. Anything else returns nil so the
// last project still applies.
struct TerminalTitleParser {
    static func project(
        from title: String?,
        home: String = NSHomeDirectory(),
        isDirectory: (String) -> Bool = TerminalTitleParser.isDirectory,
        isGitRoot: (String) -> Bool = { FileManager.default.fileExists(atPath: ($0 as NSString).appendingPathComponent(".git")) }
    ) -> String? {
        guard let path = path(from: title) else { return nil }

        if let local = localPath(path, home: home, isDirectory: isDirectory),
           let root = gitRoot(containing: local, home: home, isGitRoot: isGitRoot) {
            return (root as NSString).lastPathComponent
        }

        return gitHubFolder(in: path)
    }

    // The title from its first path-like character, if everything before it is symbols or spaces.
    private static func path(from title: String?) -> String? {
        guard let title else { return nil }

        guard let start = title.firstIndex(where: { "/~…".contains($0) }) else { return nil }
        guard title[..<start].allSatisfy({ !$0.isLetter && !$0.isNumber }) else { return nil }

        let path = title[start...].trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }

    private static func localPath(_ path: String, home: String, isDirectory: (String) -> Bool) -> String? {
        let expanded: String
        if path == "~" {
            expanded = home
        } else if path.hasPrefix("~/") {
            expanded = home + path.dropFirst()
        } else if path.hasPrefix("…/") {
            // The shell dropped the start of a long path; it is usually under the home folder.
            expanded = home + path.dropFirst()
        } else {
            expanded = path
        }

        let standardized = (expanded as NSString).standardizingPath
        return isDirectory(standardized) ? standardized : nil
    }

    // Stops below the home folder: a dotfiles repo there would otherwise claim every folder that has
    // no repo of its own.
    private static func gitRoot(containing directory: String, home: String, isGitRoot: (String) -> Bool) -> String? {
        var current = directory
        while current != "/" && current != home && !current.isEmpty {
            if isGitRoot(current) { return current }
            current = (current as NSString).deletingLastPathComponent
        }
        return nil
    }

    private static func gitHubFolder(in path: String) -> String? {
        let components = path.split(separator: "/").map(String.init)
        guard let index = components.firstIndex(of: "GitHub"), index + 1 < components.count else { return nil }

        return components[index + 1]
    }

    private static func isDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
