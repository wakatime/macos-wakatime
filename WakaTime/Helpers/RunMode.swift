import Foundation

enum RunMode {
    // True when WakaTime.app was launched by xcodebuild to host the unit tests. XCTest sets these variables
    // before the app starts, so this is reliable in main.swift, before the test bundle has loaded.
    static var isTestHost: Bool {
        isTestHost(environment: ProcessInfo.processInfo.environment)
    }

    static func isTestHost(environment: [String: String]) -> Bool {
        environment["XCTestConfigurationFilePath"] != nil || environment["XCTestBundlePath"] != nil
    }
}
