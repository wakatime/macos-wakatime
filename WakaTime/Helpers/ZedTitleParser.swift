import Foundation

struct ZedTitleParser {
    struct Result {
        let entity: String?
        let project: String?
        var entityType: EntityType = .app
    }

    private static let projectFirstVersion = [0, 162, 0]
    private static let separator = " — "
    // Zed joins the root folder names of a multi-folder window with this.
    private static let folderSeparator = ", "

    static func parse(
        _ title: String?,
        version: String?,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> Result {
        guard let title else { return Result(entity: nil, project: nil) }

        let projectFirst = usesProjectFirstTitleOrder(version)
        let options: String.CompareOptions = projectFirst ? [] : .backwards
        guard let separatorRange = title.range(of: separator, options: options) else {
            return Result(entity: nonEmpty(title), project: nil)
        }

        let prefix = nonEmpty(String(title[..<separatorRange.lowerBound]))
        let suffix = nonEmpty(String(title[separatorRange.upperBound...]))
        let entity = projectFirst ? suffix : prefix
        var project = projectFirst ? prefix : suffix

        guard let entity else { return Result(entity: nil, project: nil) }

        // Several folders in one window: the joined names are not a project, so leave it to
        // the file's repository (for a path entity) or the last project.
        if project?.contains(folderSeparator) == true {
            project = nil
        }

        // A window_title_format using ${filePath} puts the absolute path in the title; sending it
        // as a file lets wakatime-cli detect the project, language and branch from the file itself.
        let entityType: EntityType = entity.hasPrefix("/") && fileExists(entity) ? .file : .app

        return Result(entity: entity, project: entity == project ? nil : project, entityType: entityType)
    }

    private static func usesProjectFirstTitleOrder(_ version: String?) -> Bool {
        guard let components = versionComponents(version) else { return true }

        for (component, minimum) in zip(components, projectFirstVersion) where component != minimum {
            return component > minimum
        }

        return true
    }

    private static func versionComponents(_ version: String?) -> [Int]? {
        guard let version = version?.trimmingCharacters(in: .whitespacesAndNewlines), !version.isEmpty else {
            return nil
        }

        let components = version.split(separator: ".", omittingEmptySubsequences: false)
        guard components.count == 3 else { return nil }

        let numbers = components.compactMap { component -> Int? in
            guard !component.isEmpty, component.allSatisfy(\.isASCII), component.allSatisfy(\.isNumber) else {
                return nil
            }
            return Int(component)
        }

        return numbers.count == 3 ? numbers : nil
    }

    private static func nonEmpty(_ component: String) -> String? {
        let component = component.trimmingCharacters(in: .whitespacesAndNewlines)
        return component.isEmpty ? nil : component
    }
}
