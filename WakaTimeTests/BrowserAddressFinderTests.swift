import ApplicationServices
import XCTest
@testable import WakaTime

final class BrowserAddressFinderTests: XCTestCase {
    func testSkipsWebpageAndUnreadableSubtrees() {
        for role in ["AXWebArea", kAXUnknownRole, nil] as [String?] {
            let form = Element(kAXTextFieldRole, value: "wrong.example.com")
            let page = Element(role, children: [form])
            let address = Element(kAXTextFieldRole, value: "right.example.com")
            let window = Element(kAXWindowRole, children: [page, address])

            XCTAssertEqual(find(in: window), "right.example.com")
            XCTAssertEqual(page.reads[kAXChildrenAttribute, default: 0], 0)
            XCTAssertTrue(form.reads.isEmpty)
        }
    }

    func testReturnsNilWhenOnlyWebpageHasAnAddress() {
        let page = Element("AXWebArea", children: [Element(kAXTextFieldRole, value: "example.com")])

        XCTAssertNil(find(in: Element(kAXWindowRole, children: [page])))
    }

    func testPreservesDepthFirstOrderAndReadsSelectedValueOnce() {
        let first = Element(kAXTextFieldRole, value: "first.example.com/日本語/😀")
        let second = Element(kAXTextFieldRole, value: "second.example.com")
        let window = Element(kAXWindowRole, children: [Element("AXToolbar", children: [first]), second])

        XCTAssertEqual(find(in: window), "first.example.com/日本語/😀")
        XCTAssertEqual(first.reads[kAXValueAttribute], 1)
        XCTAssertEqual(first.reads[kAXChildrenAttribute, default: 0], 0)
        XCTAssertTrue(second.reads.isEmpty)
    }

    func testFindsSafariAddressByIdentifier() {
        let identifier = "WEB_BROWSER_ADDRESS_AND_SEARCH_FIELD"
        let form = Element(kAXTextFieldRole, value: "wrong.example.com", identifier: identifier)
        let address = Element("AXComboBox", value: "right.example.com", identifier: identifier)
        let window = Element(kAXWindowRole, children: [Element("AXWebArea", children: [form]), address])

        XCTAssertEqual(find(in: window, identifier: identifier), "right.example.com")
        XCTAssertTrue(form.reads.isEmpty)
        XCTAssertNil(find(in: Element(nil, value: "example.com", identifier: identifier), identifier: identifier))
    }

    func testSkipsSearchTextBeforeAddress() {
        let search = Element(kAXTextFieldRole, value: "search terms")
        let address = Element(kAXTextFieldRole, value: "https://example.com/path?q=search#result")

        XCTAssertEqual(find(in: Element(kAXWindowRole, children: [search, address])), "https://example.com/path?q=search#result")
        XCTAssertNil(find(in: Element(kAXTextFieldRole)))
    }

    func testRejectsSearchTextWithoutADomain() {
        for text in ["search terms.", "a. b", ".com", "a/b./c", String(repeating: "a", count: 100000)] {
            XCTAssertNil(find(in: Element(kAXTextFieldRole, value: text)))
        }
    }

    private func find(in root: Element, identifier: String? = nil) -> String? {
        BrowserAddressFinder.find(in: root, identifier: identifier) { $0.attribute($1) }
    }

    private final class Element {
        var reads: [String: Int] = [:]
        private let attributes: [String: Any]

        init(_ role: String?, value: String? = nil, identifier: String? = nil, children: [Element]? = nil) {
            var attributes: [String: Any] = [:]
            attributes[kAXRoleAttribute] = role
            attributes[kAXValueAttribute] = value
            attributes[kAXIdentifierAttribute] = identifier
            attributes[kAXChildrenAttribute] = children
            self.attributes = attributes
        }

        func attribute(_ name: String) -> Any? {
            reads[name, default: 0] += 1
            return attributes[name]
        }
    }
}
