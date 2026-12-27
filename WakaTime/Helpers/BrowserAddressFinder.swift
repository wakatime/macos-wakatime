import ApplicationServices
import Foundation

struct BrowserAddressFinder {
    // Chrome can omit the scheme. Only the characters around a dot are
    // needed to recognize the existing domain hint in a single-line field.
    private static let domainHint = try? NSRegularExpression(pattern: #"[^:/\s]\.[^:/\s.]"#)

    static func find<Element>(
        in root: Element,
        identifier: String? = nil,
        attribute: (Element, String) -> Any?
    ) -> String? {
        var stack = [root]
        while let element = stack.popLast() {
            // Skip the page and subtrees we can't distinguish from page content.
            guard let role = attribute(element, kAXRoleAttribute) as? String,
                  role != "AXWebArea", role != kAXUnknownRole else { continue }

            if let identifier {
                if attribute(element, kAXIdentifierAttribute) as? String == identifier {
                    return attribute(element, kAXValueAttribute) as? String
                }
            } else if role == kAXTextFieldRole,
                      let value = attribute(element, kAXValueAttribute) as? String,
                      domainHint?.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil {
                return value
            }

            if let children = attribute(element, kAXChildrenAttribute) as? [Element] {
                stack.append(contentsOf: children.reversed())
            }
        }
        return nil
    }
}
