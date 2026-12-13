import Foundation

struct ScreenshotShortcut {
    let id: Int
    let keys: String
    let title: String
    let defaultParameters: [Int]
}

@MainActor
enum ScreenshotShortcuts {
    static let all: [ScreenshotShortcut] = [
        ScreenshotShortcut(id: 28, keys: "⇧⌘3", title: "Save picture of screen as a file", defaultParameters: [51, 20, 1_179_648]),
        ScreenshotShortcut(id: 29, keys: "⌃⇧⌘3", title: "Copy picture of screen to the clipboard", defaultParameters: [51, 20, 1_441_792]),
        ScreenshotShortcut(id: 30, keys: "⇧⌘4", title: "Save picture of selected area as a file", defaultParameters: [52, 21, 1_179_648]),
        ScreenshotShortcut(id: 31, keys: "⌃⇧⌘4", title: "Copy picture of selected area to the clipboard", defaultParameters: [52, 21, 1_441_792]),
        ScreenshotShortcut(id: 184, keys: "⇧⌘5", title: "Screenshot and recording options", defaultParameters: [53, 23, 1_179_648]),
    ]

    nonisolated static let domainName = "com.apple.symbolichotkeys"
    nonisolated static let keyName = "AppleSymbolicHotKeys"
    private static var domain: CFString { domainName as CFString }
    private static var key: CFString { keyName as CFString }
    private static let activateSettings = "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"

    // Synchronize first: without it this process keeps serving a stale cached copy of another app's domain.
    static func enabledStates() -> [Int: Bool] {
        CFPreferencesAppSynchronize(domain)
        let hotkeys = CFPreferencesCopyAppValue(key, domain) as? [String: Any] ?? [:]
        var states: [Int: Bool] = [:]
        for shortcut in all {
            let entry = hotkeys[String(shortcut.id)] as? [String: Any]
            states[shortcut.id] = entry?["enabled"] as? Bool ?? true
        }
        return states
    }

    static func disableAll(completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        CFPreferencesAppSynchronize(domain)
        var hotkeys = CFPreferencesCopyAppValue(key, domain) as? [String: Any] ?? [:]
        for shortcut in all {
            let id = String(shortcut.id)
            var entry = hotkeys[id] as? [String: Any]
                ?? ["value": ["parameters": shortcut.defaultParameters, "type": "standard"] as [String: Any]]
            entry["enabled"] = false
            hotkeys[id] = entry
        }
        CFPreferencesSetAppValue(key, hotkeys as CFDictionary, domain)
        guard CFPreferencesAppSynchronize(domain) else {
            completion(false)
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: activateSettings)
        process.arguments = ["-u"]
        process.terminationHandler = { process in
            let ok = process.terminationStatus == 0
            Task { @MainActor in completion(ok) }
        }
        do {
            try process.run()
        } catch {
            completion(false)
        }
    }
}

// KVO on a suite is delivered by cfprefsd for writes from any process, as soon as they happen.
// Watching ~/Library/Preferences instead lags by up to ~10 s, since cfprefsd defers flushing plists to disk.
final class ShortcutsObserver: NSObject {
    private let defaults = UserDefaults(suiteName: ScreenshotShortcuts.domainName)
    private let onChange: @MainActor @Sendable () -> Void

    init(onChange: @escaping @MainActor @Sendable () -> Void) {
        self.onChange = onChange
        super.init()
        defaults?.addObserver(self, forKeyPath: ScreenshotShortcuts.keyName, options: [], context: nil)
        _ = defaults?.dictionary(forKey: ScreenshotShortcuts.keyName)
    }

    func invalidate() {
        defaults?.removeObserver(self, forKeyPath: ScreenshotShortcuts.keyName)
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        let onChange = onChange
        Task { @MainActor in onChange() }
    }
}
