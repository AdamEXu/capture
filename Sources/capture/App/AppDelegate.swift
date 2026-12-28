import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?
    private let setup = SetupProcess()
    private var capture: CaptureController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let capture = CaptureController { [weak self] in self?.setup.show() }
        self.capture = capture
        statusItem = StatusItemController(
            captureItems: capture.menuItems(),
            onSettings: { capture.showSettings() },
            onSetup: { [weak self] in self?.setup.show() }
        )
        if !SetupState.isComplete { setup.show() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard !NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) }) else { return }
        setup.bringToFront()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let reply = QuitDecision.make(prepare: { capture?.prepareToQuit(then: $0) ?? true }, closeSetup: setup.terminate) {
            sender.reply(toApplicationShouldTerminate: $0)
        }
        if reply == .terminateLater { (sender as? CaptureApplication)?.isAwaitingQuitReply = true }
        return reply
    }
}
