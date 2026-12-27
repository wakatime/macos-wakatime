import AppKit

class Accessibility {
    static func canAccess(_ bundleId: String, check: (CFDictionary?) -> Bool = AXIsProcessTrustedWithOptions) -> Bool {
        guard #available(macOS 27.3, *) else { return true }

        // Use the value of kAXTrustedCheckOptionTargetBundleIdentifier for builds with older SDKs.
        // Omit the prompt option so switching apps never requests access.
        return check(["AXTrustedCheckOptionTargetBundleIdentifier": bundleId] as CFDictionary)
    }

    public static func requestA11yPermission() -> Bool {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options: NSDictionary = [prompt: true]
        let appHasPermission = AXIsProcessTrustedWithOptions(options)
        return appHasPermission
    }
}
