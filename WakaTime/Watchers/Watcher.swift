import Cocoa
import Foundation
import AppKit

class Watcher: NSObject {
    let callbackQueue = DispatchQueue(label: "com.WakaTime.Watcher.callbackQueue", qos: .utility)
    private let monitorQueue = DispatchQueue(label: "com.WakaTime.Watcher.monitorQueue", qos: .utility)

    var eventSourceObserver: EventSourceObserver?
    var heartbeatEventHandler: HeartbeatEventHandler?
    // Weak: the delegate (AppDelegate) owns WakaTime, which owns this watcher (WAKA-97).
    weak var statusBarDelegate: StatusBarDelegate?
    // Starts now because the app asks for the permission at launch.
    var a11yRecheck = A11yPermissionRecheck(lastChecked: Date())
    let sessions = ForegroundSessions()
    private let observerSetupRetry = ObserverSetupRetry()

    // App versions and the Xcode build state are written on the main thread (app activation, Accessibility
    // callbacks) and read from the watcher's queues and the heartbeat sender, so both go through stateLock (WAKA-46).
    private let stateLock = NSLock()
    private var appVersions: [String: String] = [:]
    private var building = false

    var isBuilding: Bool {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return building
        }
        set {
            stateLock.lock()
            building = newValue
            stateLock.unlock()
        }
    }

    var activeApp: NSRunningApplication? { sessions.current?.app }

    private var observer: AXObserver?
    private var observingElement: AXUIElement?
    private var observingActivityTextElement: AXUIElement?
    private var fileMonitor: FileMonitor?
    private var selectedText: String?
    private var replay = HeartbeatReplay()

    // Tests pass observingWorkspace: false to drive sessions themselves.
    init(observingWorkspace: Bool = true) {
        super.init()

        eventSourceObserver = EventSourceObserver(pollIntervalInSeconds: 1)

        guard observingWorkspace else { return }

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(appChanged),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        if let app = NSWorkspace.shared.frontmostApplication {
            handleAppChanged(app)
        }
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self) // needed prior macOS 11 only
    }

    @objc private func appChanged(_ notification: Notification) {
        guard let newApp = notification.userInfo?["NSWorkspaceApplicationKey"] as? NSRunningApplication else { return }

        handleAppChanged(newApp)
    }

    private func handleAppChanged(_ app: NSRunningApplication) {
        if app != activeApp {
            // swiftlint:disable line_length
            Logging.default.log("App changed from \(activeApp?.localizedName ?? "nil") to \(app.localizedName ?? "nil") (\(app.bundleIdentifier ?? "nil"))")
            eventSourceObserver?.stop()
            // swiftlint:enable line_length
            if let oldApp = activeApp { unwatch(app: oldApp) }
            let session = sessions.begin(app)
            self.statusBarDelegate?.fetchToday()
            if let bundleId = app.bundleIdentifier, MonitoringManager.isAppMonitored(for: bundleId) {
                watch(session: session)
            }
        }

        setAppVersion(app)
    }

    func setAppVersion(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, getAppVersion(app) == nil else { return }

        // Read the bundle outside the lock so a heartbeat looking up a version never waits on the disk.
        guard let url = app.bundleURL, let bundle = Bundle(url: url) else { return }
        let version = "\(bundle.version)-\(bundle.build)".filter { !$0.isWhitespace }

        stateLock.lock()
        if appVersions[id] == nil { appVersions[id] = version }
        stateLock.unlock()
    }

    public func getAppVersion(_ app: NSRunningApplication) -> String? {
        guard let id = app.bundleIdentifier else { return nil }

        stateLock.lock()
        defer { stateLock.unlock() }
        return appVersions[id]
    }

    // attempt counts retries of a failed observer setup for this session (WAKA-88).
    private func watch(session: ForegroundSession, attempt: Int = 0) {
        let app = session.app
        setAppVersion(app)

        do {
            if MonitoringManager.isAppElectron(app) {
                let pid = app.processIdentifier
                let axApp = AXUIElementCreateApplication(pid)
                let result = AXUIElementSetAttributeValue(axApp, "AXManualAccessibility" as CFString, true as CFTypeRef)
                if result.rawValue != 0 {
                    let appName = app.localizedName ?? "UnknownApp"
                    Logging.default.log("Setting AXManualAccessibility on \(appName) failed (\(result.rawValue))")
                }
            }

            let observer = try AXObserver.create(appID: app.processIdentifier, callback: observerCallback)
            let this = Unmanaged.passUnretained(self).toOpaque()
            let axApp = AXUIElementCreateApplication(app.processIdentifier)

            try observer.add(notification: kAXFocusedUIElementChangedNotification, element: axApp, refcon: this)
            try observer.add(notification: kAXFocusedWindowChangedNotification, element: axApp, refcon: this)
            try observer.add(notification: kAXSelectedTextChangedNotification, element: axApp, refcon: this)
            if MonitoringManager.isAppElectron(app) {
                try observer.add(notification: kAXValueChangedNotification, element: axApp, refcon: this)
            }

            observer.addToRunLoop()
            self.observer = observer
            self.observingElement = axApp
            self.statusBarDelegate?.a11yStatusChanged(true)

            if MonitoringManager.isAppXcode(app), let activeWindow = axApp.activeWindow {
                if let currentPath = activeWindow.currentPath {
                    self.documentPath = currentPath
                }
                observeActivityText(activeWindow: activeWindow)
            } else {
                eventSourceObserver?.start { [weak self] in
                    self?.callbackQueue.async {
                        guard
                            self?.sessions.isCurrent(session) == true, !MonitoringManager.isAppXcode(app),
                            let bundleId = app.bundleIdentifier
                        else { return }

                        let capture = MonitoringManager.capture(app)

                        if let heartbeat = self?.replay.heartbeat(for: capture, bundleId: bundleId, session: session.id) {
                            self?.heartbeatEventHandler?.handleHeartbeatEvent(
                                app: app,
                                entity: heartbeat.entity,
                                entityType: heartbeat.entityType,
                                project: heartbeat.project,
                                language: heartbeat.language,
                                category: heartbeat.category,
                                isWrite: false
                            )
                        }
                    }
                }
            }
        } catch {
            Logging.default.log("Failed to setup AXObserver: \(error.localizedDescription)")

            // A partly set up observer was never added to the run loop or stored, so it is released here along
            // with the notifications it was given. The app could be still launching, so try again for this
            // session; retrying does not prompt, so it does not depend on the permission setting (WAKA-88).
            let retry: (ForegroundSession, Int) -> Void = { [weak self] session, attempt in
                self?.watch(session: session, attempt: attempt)
            }
            if observerSetupRetry.failed(attempt: attempt, session: session, sessions: sessions, retry: retry) {
                Logging.default.log("Retrying AXObserver setup for \(app.localizedName ?? "nil") in \(observerSetupRetry.delay)s")
            }

            guard PropertiesManager.shouldRequestA11yPermission else {
                return
            }

            // Only reads the permission to update the menu: the system prompt is shown at launch and from the menu
            // item, and a failed setup here (retries included) must not reopen it every minute (WAKA-88).
            if a11yRecheck.shouldCheck() {
                self.statusBarDelegate?.a11yStatusChanged(Accessibility.hasA11yPermission())
            }
        }
    }

    private func unwatch(app: NSRunningApplication) {
        if let observer {
            observer.removeFromRunLoop()
            guard let observingElement else { fatalError("observingElement should not be nil here") }

            try? observer.remove(notification: kAXFocusedUIElementChangedNotification, element: observingElement)
            try? observer.remove(notification: kAXFocusedWindowChangedNotification, element: observingElement)
            try? observer.remove(notification: kAXSelectedTextChangedNotification, element: observingElement)
            if MonitoringManager.isAppElectron(app) {
                try? observer.remove(notification: kAXValueChangedNotification, element: observingElement)
            }

            self.observingElement = nil
            self.observer = nil
        }

        // The file monitor's events belong to the session that created it. Forget the document too, so that
        // coming back to Xcode starts a monitor for the new session instead of keeping a stale one.
        fileMonitor = nil
        documentPath = nil
    }

    func observeActivityText(activeWindow: AXUIElement) {
        let this = Unmanaged.passUnretained(self).toOpaque()
        activeWindow.traverseDown { element in
            if let id = element.id, id == "Activity Text" {
                // Remove previously observed "Activity Text" value observer, if any
                if let observingActivityTextElement {
                    try? self.observer?.remove(notification: kAXValueChangedNotification, element: observingActivityTextElement)
                }

                do {
                    // Update the current isBuilding state when the observed "Activity Text" UI element changes
                    self.isBuilding = checkIsBuilding(activityText: element.value)

                    if let path = self.documentPath {
                        self.handleNotificationEvent(path: path, isWrite: false)
                    }

                    // Try to add observer to the current "Activity Text" UI element
                    try self.observer?.add(notification: kAXValueChangedNotification, element: element, refcon: this)
                    observingActivityTextElement = element
                } catch {
                    observingActivityTextElement = nil
                }
                return false // "Activity Text" element found, abort traversal
            }
            return true // continue traversal
        }
    }

    func checkIsBuilding(activityText: String?) -> Bool {
        activityText == "Build" || (activityText?.contains("Building") == true)
    }

    var documentPath: URL? {
        didSet {
            if documentPath != oldValue {
                guard let newPath = documentPath else { return }

                Logging.default.log("Document changed: \(newPath)")

                handleNotificationEvent(path: newPath, isWrite: false)
                fileMonitor = nil
                let session = sessions.current
                fileMonitor = FileMonitor(filePath: newPath, queue: monitorQueue)
                fileMonitor?.fileChangedEventHandler = { [weak self] in
                    self?.handleNotificationEvent(path: newPath, isWrite: true, session: session)
                }
            }
        }
    }

    // session is the one the event was observed in; nil means the current one. The event is dropped if that
    // session has ended by the time it is sent.
    public func handleNotificationEvent(path: URL, isWrite: Bool, session: ForegroundSession? = nil) {
        guard let session = session ?? sessions.current else { return }

        let category = isBuilding ? Category.building : Category.coding

        callbackQueue.async {
            guard self.sessions.isCurrent(session) else {
                Logging.default.log("Dropped \(isWrite ? "write" : "activity") on \(path.path) from a previous app")
                return
            }

            self.heartbeatEventHandler?.handleHeartbeatEvent(
                app: session.app,
                entity: path.path,
                entityType: .file,
                project: nil,
                language: nil,
                category: category,
                isWrite: isWrite
            )
        }
    }
}

private func observerCallback(
    _ observer: AXObserver,
    _ element: AXUIElement,
    _ notification: CFString,
    _ refcon: UnsafeMutableRawPointer?
) {
    guard let refcon = refcon else { return }

    let this = Unmanaged<Watcher>.fromOpaque(refcon).takeUnretainedValue()

    guard let app = this.activeApp else { return }

    let axNotification = AXUIElementNotification.notificationFrom(string: notification as String)
    switch axNotification {
        case .selectedTextChanged:
            if MonitoringManager.isAppXcode(app) {
                guard
                    !element.selectedText.isEmpty,
                    let currentPath = element.currentPath
                else { return }
                this.heartbeatEventHandler?.handleHeartbeatEvent(
                    app: app,
                    entity: currentPath.path,
                    entityType: EntityType.file,
                    project: nil,
                    language: nil,
                    category: this.isBuilding ? Category.building : Category.coding,
                    isWrite: false)
            }
        case .focusedUIElementChanged:
            if MonitoringManager.isAppXcode(app) {
                guard let currentPath = element.currentPath else { return }

                this.documentPath = currentPath
            }
        case .focusedWindowChanged:
            if MonitoringManager.isAppXcode(app) {
                this.observeActivityText(activeWindow: element)
            }
        case .valueChanged:
            if MonitoringManager.isAppXcode(app) {
                if let id = element.id, id == "Activity Text" {
                    this.isBuilding = this.checkIsBuilding(activityText: element.value)
                    if let path = this.documentPath {
                        this.handleNotificationEvent(path: path, isWrite: false)
                    }
                }
            }
        default:
            break
    }
}

// Decides what to send for each capture, per app. A failed Accessibility read repeats the app's last heartbeat,
// since such failures are usually momentary. A filtered browser site sends nothing and forgets the last
// heartbeat, so a later failed read cannot replay the previous site while the excluded one is open (WAKA-33).
// Replay is bounded: only within the foreground session that captured the heartbeat, since the user may have
// navigated while the app was in the background, and only for replayWindow after that capture, the throttle's
// two minutes, so sustained failures stop reporting a page the user may have left long ago (WAKA-91).
struct HeartbeatReplay {
    static let replayWindow: TimeInterval = 120

    private struct Captured {
        let heartbeat: HeartbeatData
        let time: Date
        let session: Int
    }

    private let now: () -> Date
    private var lastCaptured = [String: Captured]()

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    mutating func heartbeat(for capture: HeartbeatCapture, bundleId: String, session: Int) -> HeartbeatData? {
        switch capture {
            case .captured(let heartbeat):
                lastCaptured[bundleId] = Captured(heartbeat: heartbeat, time: now(), session: session)
                return heartbeat
            case .filtered:
                lastCaptured[bundleId] = nil
                return nil
            case .unavailable:
                guard
                    let last = lastCaptured[bundleId],
                    last.session == session,
                    now().timeIntervalSince(last.time) <= Self.replayWindow
                else {
                    lastCaptured[bundleId] = nil
                    return nil
                }
                return last.heartbeat
        }
    }
}
