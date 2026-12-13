import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?
    private var setup: SetupWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = StatusItemController { [weak self] in self?.showSetup() }
        if !SetupState.isComplete { showSetup() }
    }

    private func showSetup() {
        if setup == nil {
            setup = SetupWindowController { [weak self] in self?.setup = nil }
        }
        setup?.show()
    }
}
