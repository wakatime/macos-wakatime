import Foundation

struct ConfigFile {
    private static var userHome: [String] {
        FileManager.default.homeDirectoryForCurrentUser.pathComponents
    }

    public static var resourcesFolder: [String] {
        userHome + [".wakatime"]
    }

    private static var filePath: String {
        NSString.path(withComponents: userHome + [".wakatime.cfg"])
    }

    private static var filePathInternal: String {
        NSString.path(withComponents: resourcesFolder + ["wakatime-internal.cfg"])
    }

    static func getSetting(section: String, key: String, internalConfig: Bool = false) -> String? {
        let file = internalConfig ? filePathInternal : filePath
        let contents: String
        do {
            contents = try String(contentsOfFile: file)
        } catch {
            Logging.default.log("Failed reading \(file): " + error.localizedDescription)
            return nil
        }
        return value(in: contents, section: section, key: key)
    }

    static func setSetting(section: String, key: String, val: String, internalConfig: Bool = false) {
        setSetting(section: section, key: key, val: val, file: internalConfig ? filePathInternal : filePath)
    }

    // Rewrites only the one setting and leaves every other line, comment and blank line of the file as it was.
    // A file that exists but cannot be read is left alone rather than replaced, and the write is atomic, so a
    // failure keeps the previous file (WAKA-37).
    @discardableResult
    static func setSetting(section: String, key: String, val: String, file: String) -> Bool {
        let contents: String
        do {
            contents = try String(contentsOfFile: file, encoding: .utf8)
        } catch CocoaError.fileReadNoSuchFile {
            contents = ""
        } catch {
            Logging.default.log("Not saving \(key): failed reading \(file): " + error.localizedDescription)
            return false
        }

        do {
            let updated = updating(contents, section: section, key: key, value: val)
            try updated.write(to: URL(fileURLWithPath: file), atomically: true, encoding: .utf8)
            return true
        } catch {
            Logging.default.log("Failed writing \(file): " + error.localizedDescription)
            return false
        }
    }

    // MARK: Parsing

    // The reader and writer share these, so both see the same section, key and value on each line.

    private enum Line {
        case section(String)
        case setting(key: String, value: String)
        // Blank lines, comments and indented continuation lines of a multi-line value.
        case other
    }

    private static func parse(_ line: String) -> Line {
        if let first = line.first, first == " " || first == "\t" { return .other }

        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
            return .section(trimmed.dropFirst().dropLast().trimmingCharacters(in: .whitespaces))
        }
        if trimmed.hasPrefix("#") || trimmed.hasPrefix(";") { return .other }

        // Split on the first "=" only: values such as URLs may contain more.
        guard let separator = trimmed.firstIndex(of: "=") else { return .other }

        return .setting(
            key: trimmed[..<separator].trimmingCharacters(in: .whitespaces),
            value: trimmed[trimmed.index(after: separator)...].trimmingCharacters(in: .whitespaces)
        )
    }

    static func value(in contents: String, section: String, key: String) -> String? {
        var currentSection = ""
        for line in contents.components(separatedBy: "\n") {
            switch parse(line) {
                case .section(let name):
                    currentSection = name
                case .setting(let lineKey, let value) where currentSection == section && lineKey == key:
                    return value
                default:
                    break
            }
        }
        return nil
    }

    static func updating(_ contents: String, section: String, key: String, value: String) -> String {
        let setting = key + " = " + value
        // components keeps blank lines, and a trailing "" for the final newline.
        var lines = contents.isEmpty ? [] : contents.components(separatedBy: "\n")
        var currentSection = ""
        var found = false
        var insertAt: Int?
        var index = 0

        while index < lines.count {
            let parsed = parse(lines[index])
            if case .section(let name) = parsed {
                currentSection = name
                if name == section { insertAt = index + 1 }
            } else if currentSection == section {
                if case .setting(let lineKey, _) = parsed, lineKey == key {
                    if found {
                        lines.remove(at: index)
                        continue
                    }
                    lines[index] = setting
                    found = true
                } else if !lines[index].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    insertAt = index + 1
                }
            }
            index += 1
        }

        if found { return lines.joined(separator: "\n") }

        if let insertAt {
            lines.insert(setting, at: insertAt)
            return lines.joined(separator: "\n")
        }

        // No such section: append it, separated from any existing content by a blank line.
        if lines.last == "" { lines.removeLast() }
        if !lines.isEmpty { lines.append("") }
        lines += ["[" + section + "]", setting, ""]
        return lines.joined(separator: "\n")
    }
}
