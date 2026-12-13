import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?
    private let setup = SetupProcess()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = StatusItemController { [weak self] in self?.setup.show() }
        if !SetupState.isComplete { setup.show() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        setup.bringToFront()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        setup.terminate { sender.reply(toApplicationShouldTerminate: true) } ? .terminateLater : .terminateNow
    }
}
