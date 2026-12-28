import AppKit
import os

@MainActor
final class SettingsWindowController: NSObject {
    static let shared = SettingsWindowController()

    func show() {
        Logger.capture.info("Settings window requested")
    }
}
