import Foundation

extension URL {
    init?(stringWithoutScheme string: String) {
        let prefix = string.prefix(8).lowercased()
        if prefix.hasPrefix("http://") || prefix.hasPrefix("https://") {
            self.init(string: string)
        } else {
            self.init(string: "https://\(string)")
        }
    }
}
