import Foundation

class FilterManager {
    private static let lock = NSLock()
    private static var cachedList = ""
    private static var cachedPatterns = [NSRegularExpression]()

    static func filterBrowsedSites(_ url: String) -> Bool {
        let type = PropertiesManager.filterType
        let list = type == .allowlist ? PropertiesManager.allowlist : PropertiesManager.denylist
        return filterBrowsedSites(url, type: type, list: list)
    }

    static func filterBrowsedSites(_ url: String, type: PropertiesManager.FilterType, list: String) -> Bool {
        // Some browsers omit the scheme even when a filter includes it.
        let addresses = [url, "http://" + url, "https://" + url]
        let matched = patterns(for: list).contains { pattern in
            addresses.contains { address in
                pattern.firstMatch(in: address, range: NSRange(address.startIndex..., in: address)) != nil
            }
        }
        return type == .allowlist ? matched : !matched
    }

    private static func patterns(for list: String) -> [NSRegularExpression] {
        lock.lock()
        defer { lock.unlock() }

        // Retain only the active rules. Never cache a URL or a filter decision.
        if !cachedList.utf8.elementsEqual(list.utf8) {
            cachedPatterns = list.components(separatedBy: "\n").compactMap {
                try? NSRegularExpression(pattern: $0.trimmingCharacters(in: .whitespaces))
            }
            cachedList = list
        }
        return cachedPatterns
    }
}
