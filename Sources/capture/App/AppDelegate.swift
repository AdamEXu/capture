import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?
    private var setup: SetupWindowController?
    private var capture: CaptureController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let capture = CaptureController { [weak self] in self?.showSetup() }
        self.capture = capture
        statusItem = StatusItemController(captureItems: capture.menuItems()) { [weak self] in self?.showSetup() }
        if !SetupState.isComplete { showSetup() }
    }

    private func showSetup() {
        if setup == nil {
            setup = SetupWindowController { [weak self] in self?.setup = nil }
        }
        setup?.show()
    }
}
