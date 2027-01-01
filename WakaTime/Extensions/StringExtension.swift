import Foundation

extension String {
    func trim() -> String {
        self.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
    }
}
