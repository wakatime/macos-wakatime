import Cocoa

// As the unit tests' host, run without the app delegate: its startup installs wakatime-cli, watches the frontmost
// app, fetches Today from the configured server and writes the user's log, all against the real ~/.wakatime.
// Kept in a global because NSApplication holds its delegate weakly.
let delegate: AppDelegate? = RunMode.isTestHost ? nil : AppDelegate()
let application = NSApplication.shared
application.delegate = delegate
application.run()
