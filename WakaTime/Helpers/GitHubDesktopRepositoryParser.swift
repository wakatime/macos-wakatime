import Foundation

// GitHub Desktop always titles its window "GitHub Desktop". The selected repository is only in the accessibility
// title of the toolbar's "Current Repository" button, which reads "Current Repository <name>", where <name> is
// the repository's alias, else its GitHub name, else its folder name. With nothing selected the button shows
// "Select a Repository", or "No Repositories" when none were added. GitHub Desktop is not localized, so these
// strings are the same in every locale (WAKA-89).
struct GitHubDesktopRepositoryParser {
    private static let label = "Current Repository"
    private static let noSelection: Set<String> = ["Select a Repository", "No Repositories"]

    static func isRepositoryButton(title: String?) -> Bool {
        title?.hasPrefix(label) ?? false
    }

    static func repository(from title: String?) -> String? {
        guard let title, isRepositoryButton(title: title) else { return nil }

        let repository = title.dropFirst(label.count).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !repository.isEmpty, !noSelection.contains(repository) else { return nil }
        return repository
    }
}
