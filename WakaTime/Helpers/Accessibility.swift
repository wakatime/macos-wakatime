import AppKit

class Accessibility {
    public static func requestA11yPermission() -> Bool {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options: NSDictionary = [prompt: true]
        let appHasPermission = AXIsProcessTrustedWithOptions(options)
        return appHasPermission
    }

    // Reads the permission without showing the system prompt, for checks the user did not ask for (WAKA-88).
    public static func hasA11yPermission() -> Bool {
        AXIsProcessTrusted()
    }
}
