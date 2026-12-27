import XCTest
@testable import WakaTime

final class AccessibilityTests: XCTestCase {
    func testChecksOnlyTheRequestedAppWithoutPromptingOrCachingAccess() {
        var allowed = "com.apple.Safari"
        let check: (CFDictionary?) -> Bool = { options in
            let values = options as? [String: String]
            XCTAssertEqual(values?.count, 1)
            return values?["AXTrustedCheckOptionTargetBundleIdentifier"] == allowed
        }

        if #available(macOS 27.3, *) {
            XCTAssertTrue(Accessibility.canAccess("com.apple.Safari", check: check))
            XCTAssertFalse(Accessibility.canAccess("com.apple.dt.Xcode", check: check))
            allowed = "com.apple.dt.Xcode"
            XCTAssertFalse(Accessibility.canAccess("com.apple.Safari", check: check))
            XCTAssertTrue(Accessibility.canAccess("com.apple.dt.Xcode", check: check))
        } else {
            XCTAssertTrue(Accessibility.canAccess("com.apple.dt.Xcode") { _ in
                XCTFail("Older systems should use the existing observer setup")
                return false
            })
        }
    }
}
