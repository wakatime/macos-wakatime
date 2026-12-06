import AppKit

class SettingsWindowController: NSWindowController, NSTextFieldDelegate, NSWindowDelegate {
    public let settingsView = SettingsView()

    convenience init() {
        self.init(window: nil)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 470),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = "Settings"
        window.contentView = settingsView
        self.window = window
        window.delegate = self
        settingsView.adjustWindowSize(animate: false)
    }

    // Closing the window does not end editing by itself; ending it here saves a key that is still being typed.
    func windowWillClose(_ notification: Notification) {
        window?.makeFirstResponder(nil)
    }
}
