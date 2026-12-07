import Foundation

// Where an app's project comes from, and whether wakatime-cli may fall back to the last project for it. The
// title parsers and the fallback rule used to sit in different files, so adding a terminal meant changing both
// and keeping their bundle IDs in step; each app's case here decides both (WAKA-36).
enum ProjectSource: Equatable {
    // Ghostty, cmux, Alacritty: the working folder in the title, else the last project.
    case terminalTitle
    // Zed: the project in the title, else the last project.
    case zedTitle
    // T3 Code: the project in the title. Not a place code is written, so never the last project.
    case t3CodeTitle
    // Editors and terminals that name no project here: wakatime-cli finds it or uses the last project.
    case lastProject
    // Everything else, including browsers (project from the address) and generic apps: never the last
    // project, since generic apps default to the coding category.
    case other

    // Terminals with no MonitoredApp case, so monitored as generic apps.
    static let genericTerminalBundleIds: Set<String> = ["com.mitchellh.ghostty", "com.cmuxterm.app", "org.alacritty"]

    init(app: MonitoredApp?, bundleId: String?) {
        switch app {
            case .zed:
                self = .zedTitle
            case .t3code:
                self = .t3CodeTitle
            case .iterm2, .terminal, .warp, .xcode:
                self = .lastProject
            case nil:
                if let bundleId, Self.genericTerminalBundleIds.contains(bundleId) {
                    self = .terminalTitle
                } else {
                    self = .other
                }
            default:
                self = .other
        }
    }

    var readsTitle: Bool {
        switch self {
            case .terminalTitle, .zedTitle, .t3CodeTitle:
                return true
            case .lastProject, .other:
                return false
        }
    }

    var allowsLastProject: Bool {
        switch self {
            case .terminalTitle, .zedTitle, .lastProject:
                return true
            case .t3CodeTitle, .other:
                return false
        }
    }

    // appVersion matters only for Zed, whose title order changed in 0.162.
    func project(fromTitle title: String?, appVersion: String?) -> String? {
        switch self {
            case .terminalTitle:
                return TerminalTitleParser.project(from: title)
            case .zedTitle:
                return ZedTitleParser.parse(title, version: appVersion).project
            case .t3CodeTitle:
                return T3CodeTitleParser.project(from: title)
            case .lastProject, .other:
                return nil
        }
    }

    func projectArguments(project: String?) -> [String] {
        if let project {
            return ["--project", project]
        }
        // The last branch only belongs with the last project; next to any other project it names a branch
        // of a different repo.
        guard allowsLastProject else { return [] }

        return ["--alternate-project", "<<LAST_PROJECT>>", "--alternate-branch", "<<LAST_BRANCH>>"]
    }
}
