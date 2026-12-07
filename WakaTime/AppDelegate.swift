import AppUpdater
import Cocoa
import UserNotifications

class AppDelegate: NSObject, NSApplicationDelegate, StatusBarDelegate, UNUserNotificationCenterDelegate {
    var window: NSWindow!
    var statusBarItem: NSStatusItem!
    let menu = NSMenu()
    var statusBarA11yItem: NSMenuItem!
    var statusBarA11ySeparator: NSMenuItem!
    var statusBarA11yStatus: Bool = true
    var settingsWindowController = SettingsWindowController()
    var monitoredAppsWindowController = MonitoredAppsWindowController()
    var wakaTime: WakaTime?

    @Atomic var lastBrowserWarningTime = 0
    // Set before anything can call fetchToday; a lazy var would race between the threads that do (WAKA-107).
    private var todayRefresher: TodayRefresher!

    let updater = AppUpdater(owner: "buluma", repo: "macos-wakatime")

    func applicationDidFinishLaunching(_ aNotification: Notification) {
        // Configure logging to a log file if activated by the user
        if PropertiesManager.shouldLogToFile {
            Logging.default.activateLoggingToFile()
        }

        Logging.default.log("Starting WakaTime")

        // Handle deep links
        let eventManager = NSAppleEventManager.shared()
        eventManager.setEventHandler(
            self,
            andSelector: #selector(handleGetURL(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL)
        )

        let statusBar = NSStatusBar.system
        statusBarItem = statusBar.statusItem(withLength: NSStatusItem.variableLength)
        statusBarItem.button?.image = NSImage(named: NSImage.Name("WakaTime"))

        // refresh code time text when status bar icon clicked
        statusBarItem.button?.target = self
        statusBarItem.button?.action = #selector(AppDelegate.onClick(_:))
        statusBarItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        statusBarA11yItem = NSMenuItem(
            title: "* A11y permission needed *",
            action: #selector(AppDelegate.a11yClicked(_:)),
            keyEquivalent: "")
        statusBarA11yItem.isHidden = true
        menu.addItem(statusBarA11yItem)
        statusBarA11ySeparator = NSMenuItem.separator()
        menu.addItem(statusBarA11ySeparator)
        statusBarA11ySeparator.isHidden = true
        menu.addItem(withTitle: "Dashboard", action: #selector(AppDelegate.dashboardClicked(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Settings", action: #selector(AppDelegate.settingsClicked(_:)), keyEquivalent: "")
        menu.addItem(
            withTitle: "Monitored Apps",
            action: #selector(AppDelegate.monitoredAppsClicked(_:)),
            keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(
            withTitle: "Check for Updates",
            action: #selector(AppDelegate.checkForUpdatesClicked(_:)),
            keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Quit", action: #selector(AppDelegate.quitClicked(_:)), keyEquivalent: "")

        todayRefresher = TodayRefresher { [unowned self] in self.runTodayCLI() }
        wakaTime = WakaTime(self)

        settingsWindowController.settingsView.delegate = self

        Task.detached(priority: .background) {
            self.fetchToday()
        }

        // request notifications permission
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            guard granted else {
                if let msg = error?.localizedDescription {
                    Logging.default.log(msg)
                }
                return
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Logging.default.log("WakaTime will terminate")
    }

    @objc func handleGetURL(_ event: NSAppleEventDescriptor, withReplyEvent replyEvent: NSAppleEventDescriptor) {
        // Handle deep links
        guard let urlString = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: urlString),
              url.scheme == "wakatime",
              let link = DeepLink(rawValue: url.host ?? "")
        else { return }

        switch link {
            case .settings:
                showSettings()
            case .monitoredApps:
                showMonitoredApps()
        }
    }

    @objc func dashboardClicked(_ sender: AnyObject) {
        let defaultUrl = "https://wakatime.com/"

        var url = ConfigFile.getSetting(section: "settings", key: "api_url") ?? defaultUrl
        if url.isEmpty {
            url = defaultUrl
        }

        url = url
            .replacingOccurrences(of: "://api.", with: "://")
            .replacingOccurrences(of: "/api/v1", with: "")
            .replacingOccurrences(of: "^api\\.", with: "", options: .regularExpression)
            .replacingOccurrences(of: "/api", with: "")

        if let url = URL(string: url) {
            NSWorkspace.shared.open(url)
        } else {
            if url != defaultUrl {
                if let url = URL(string: defaultUrl) {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    @objc func settingsClicked(_ sender: AnyObject) {
        showSettings()
    }

    @objc func monitoredAppsClicked(_ sender: AnyObject) {
        showMonitoredApps()
    }

    @objc func checkForUpdatesClicked(_ sender: AnyObject) {
        updater.check {
            self.toastNotification("Updating to latest release")
        }.catch(policy: .allErrors) { error in
            if error.isCancelled {
                let alert = NSAlert()
                alert.messageText = "Up to date"
                alert.informativeText = "You have the latest version (\(Bundle.main.version))."
                alert.alertStyle = NSAlert.Style.warning
                alert.addButton(withTitle: "OK")
                alert.runModal()
            } else {
                Logging.default.log(String(describing: error))
                let alert = NSAlert()
                alert.messageText = "Error"
                let max = 200
                if error.localizedDescription.count <= max {
                    alert.informativeText = error.localizedDescription
                } else {
                    alert.informativeText = String(error.localizedDescription.prefix(max).appending("…"))
                }
                alert.alertStyle = NSAlert.Style.warning
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
        }
    }

    @objc func a11yClicked(_ sender: AnyObject) {
        a11yStatusChanged(Accessibility.requestA11yPermission())
    }

    @objc func quitClicked(_ sender: AnyObject) {
        NSApplication.shared.terminate(self)
    }

    @objc func onClick(_ sender: NSStatusItem) {
        Task.detached(priority: .background) {
            self.fetchToday()
        }
        // statusBarItem.popUpMenu(menu)
        statusBarItem.menu = menu
    }

    func a11yStatusChanged(_ hasPermission: Bool) {
        guard statusBarA11yStatus != hasPermission else { return }

        statusBarA11yStatus = hasPermission
        if hasPermission {
            statusBarItem.button?.image = NSImage(named: NSImage.Name("WakaTime"))
        } else {
            statusBarItem.button?.image = NSImage(named: NSImage.Name("WakaTimeDisabled"))
        }
        statusBarA11yItem.isHidden = hasPermission
        statusBarA11ySeparator.isHidden = hasPermission
    }

    private func checkBrowserDuplicateTracking() {
        // Warn about using both Browser extension and Mac app tracking a browser at same time, once per 12 hrs
        let time = Int(NSDate().timeIntervalSince1970)
        if time - lastBrowserWarningTime > Dependencies.twelveHours && MonitoringManager.isMonitoringBrowsing {
            Task {
                if let browser = await Dependencies.recentBrowserExtension() {
                    lastBrowserWarningTime = time
                    toastNotification("Warning: WakaTime \(browser) extension detected. " +
                        "It’s recommended to only track browsing activity with the \(browser) " +
                        "extension or Mac Desktop app, but not both.")
                }
            }
        }
    }

    private func showSettings() {
        NSApp.activate(ignoringOtherApps: true)
        settingsWindowController.settingsView.setBrowserVisibility()
        settingsWindowController.showWindow(self)
    }

    private func showMonitoredApps() {
        NSApp.activate(ignoringOtherApps: true)
        monitoredAppsWindowController.showWindow(self)
    }

    internal func toastNotification(_ title: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = " "

        let uuidString = UUID().uuidString
        let request = UNNotificationRequest(
        identifier: uuidString,
        content: content, trigger: nil)

        let notificationCenter = UNUserNotificationCenter.current()
        notificationCenter.delegate = self

        notificationCenter.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }

            DispatchQueue.main.async {
                notificationCenter.add(request)
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        if #available(macOS 11.0, *) {
            completionHandler([.banner, .sound])
        } else {
            completionHandler([.alert, .sound]) // Fallback for older macOS versions
        }
    }

    private func setText(_ text: String) {
        DispatchQueue.main.async {
            Logging.default.log("Set status bar text: \(text)")
            self.statusBarItem.button?.title = text.isEmpty ? text : " " + text
        }
    }

    internal func fetchToday() {
        guard PropertiesManager.shouldDisplayTodayInStatusBar else {
            setText("")
            return
        }

        // Runs wakatime-cli on the refresher's queue, never on the caller's thread (WAKA-107).
        todayRefresher.refresh { text in
            // The setting may have been turned off while the CLI ran.
            guard PropertiesManager.shouldDisplayTodayInStatusBar else { return }

            self.setText(text)
        }
    }

    // Today's text from wakatime-cli, nil when it could not run or exited non-zero (WAKA-107).
    private func runTodayCLI() -> String? {
        let cli = Dependencies.cliPath
        let process = Process()
        process.launchPath = cli
        let args = [
            "--today",
            "--today-hide-categories",
            "true",
            "--plugin",
            "macos-wakatime/" + Bundle.main.version,
        ]

        Logging.default.log("Fetching coding activity for Today from api: \(args)")

        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.execute()
        } catch {
            Logging.default.log("Failed to run wakatime-cli fetching Today coding activity: \(error)")
            return nil
        }

        let handle = pipe.fileHandleForReading
        let data = handle.readDataToEndOfFile()
        process.waitUntilExit()

        checkBrowserDuplicateTracking()

        guard process.terminationStatus == 0 else {
            Logging.default.log("wakatime-cli fetching Today coding activity exited with \(process.terminationStatus)")
            return nil
        }

        return (String(data: data, encoding: String.Encoding.utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
