import Foundation

// T3 Code titles its window "<project> / <thread>", or "No project / <thread>" for a thread outside a project.
struct T3CodeTitleParser {
    private static let separator = " / "
    private static let noProject = "No project"

    static func project(from title: String?) -> String? {
        guard
            let title,
            let range = title.range(of: separator)
        else { return nil }

        let project = title[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        let thread = title[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !project.isEmpty, !thread.isEmpty, project != noProject else { return nil }
        return project
    }
}
