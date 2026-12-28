import AppKit

@MainActor
struct FocusReturn {
    private let app: NSRunningApplication?

    // Nil when capture is already active, since there is no other app to return to.
    init?() {
        guard !NSApp.isActive else { return nil }
        app = NSWorkspace.shared.frontmostApplication
    }

    func restore() {
        guard NSApp.isActive, let app, !app.isTerminated else { return }
        NSApp.yieldActivation(to: app)
        app.activate(from: .current)
    }
}
