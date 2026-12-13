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

    static let preferencesDirectory = NSHomeDirectory() + "/Library/Preferences"
    private static var domain: CFString { "com.apple.symbolichotkeys" as CFString }
    private static var key: CFString { "AppleSymbolicHotKeys" as CFString }
    private static let activateSettings = "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"

    // Read from disk rather than CFPreferences: this process's cached copy of another app's domain goes stale.
    static func enabledStates() -> [Int: Bool] {
        let url = URL(fileURLWithPath: preferencesDirectory + "/com.apple.symbolichotkeys.plist")
        let plist = (try? Data(contentsOf: url)).flatMap {
            try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any]
        }
        let hotkeys = plist?["AppleSymbolicHotKeys"] as? [String: Any] ?? [:]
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

final class DirectoryWatcher {
    private let source: DispatchSourceFileSystemObject

    // Watches the directory, not the file: cfprefsd replaces plists atomically, which orphans a file descriptor.
    init?(path: String, onChange: @escaping @MainActor @Sendable () -> Void) {
        let descriptor = open(path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { onChange() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
    }

    func cancel() {
        source.cancel()
    }
}
