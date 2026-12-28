import AppKit

@MainActor
final class ModalAlertPresenter: AlertPresenter {
    private var window: NSWindow?
    private var focus: FocusReturn?

    // A modal session started from a main queue block would keep that queue blocked until it is answered.
    // Leaving out event tracking waits for an open menu or a drag to end.
    func present(_ alert: CaptureAlert, then answer: @escaping @MainActor (AlertChoice) -> Void) {
        RunLoop.main.perform(inModes: [.default, .modalPanel]) {
            MainActor.assumeIsolated { answer(self.run(alert.makeAlert())) }
        }
    }

    func bringToFront() {
        guard let window else { return }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func finish() {
        focus?.restore()
        focus = nil
    }

    private func run(_ alert: NSAlert) -> AlertChoice {
        if focus == nil { focus = FocusReturn() }
        window = alert.window
        alert.window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        RunLoop.main.perform(inModes: [.modalPanel]) {
            MainActor.assumeIsolated { self.bringToFront() }
        }
        NSApp.activate()
        defer { window = nil }
        return CaptureAlert.choice(for: alert.runModal())
    }
}
