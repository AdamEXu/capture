import AppKit
import ServiceManagement

@MainActor
enum ScreenRecording {
    private static let requestedKey = "requestedScreenRecording"

    static var isGranted: Bool { CGPreflightScreenCaptureAccess() }

    static var wasRequested: Bool { UserDefaults.standard.bool(forKey: requestedKey) }

    static func request() {
        if wasRequested {
            openSettings()
        } else {
            UserDefaults.standard.set(true, forKey: requestedKey)
            CGRequestScreenCaptureAccess()
        }
    }

    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    static func relaunch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open \"$0\"",
            Bundle.main.bundlePath, String(ProcessInfo.processInfo.processIdentifier),
        ]
        guard (try? process.run()) != nil else { return }
        NSApp.terminate(nil)
        // Only a cancelled quit gets here. Left running, the shell would reopen capture after some later quit.
        process.terminate()
    }
}

@MainActor
enum KeyboardSettings {
    static func open() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
    }
}

@MainActor
enum LoginItem {
    enum State { case enabled, disabled, needsApproval }

    static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: .enabled
        case .requiresApproval: .needsApproval
        default: .disabled
        }
    }

    static func setEnabled(_ enabled: Bool) {
        if enabled {
            try? SMAppService.mainApp.register()
        } else {
            try? SMAppService.mainApp.unregister()
        }
    }

    static func openSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
