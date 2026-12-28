import AppKit

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController(store: .shared)

    private static let fadeDuration: TimeInterval = 0.12
    private static let resizeDuration: TimeInterval = 0.22

    private let store: SettingsStore
    private var window: NSWindow?
    private var content: SettingsView?
    private var observation: SettingsObservation?
    private var previousApp: NSRunningApplication?
    private var isCompact = false
    private var transition = 0

    init(store: SettingsStore) {
        self.store = store
    }

    func show() {
        if !NSApp.isActive { previousApp = NSWorkspace.shared.frontmostApplication }
        let window = window ?? makeWindow()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        // Activation can be refused when the request comes from the preview, a non-activating panel.
        window.orderFrontRegardless()
    }

    func makeWindow() -> NSWindow {
        let settings = store.settings
        isCompact = settings.hideDelay == .immediately
        let content = SettingsView(settings: settings) { [store] in store.update($0) }
        content.cornerCard.isHidden = isCompact
        let window = SettingsWindow(contentRect: content.frame, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "capture settings"
        window.titlebarSeparatorStyle = .line
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .moveToActiveSpace
        window.contentView = content
        window.delegate = self
        if let screen = NSScreen.underCursor {
            window.setFrame(SettingsWindowFrame.centered(window.frame.size, in: screen.visibleFrame), display: false)
        }
        observation = store.observe { [weak self] in self?.settingsDidChange($0) }
        self.content = content
        self.window = window
        return window
    }

    private func settingsDidChange(_ settings: CaptureSettings) {
        content?.show(settings)
        let compact = settings.hideDelay == .immediately
        guard compact != isCompact else { return }
        isCompact = compact
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            jump(toCompact: compact)
        } else {
            animate(toCompact: compact)
        }
    }

    private func jump(toCompact compact: Bool) {
        guard let window, let content else { return }
        transition += 1
        content.cornerCard.alphaValue = 1
        content.cornerCard.isHidden = compact
        window.setFrame(frame(of: window, compact: compact), display: true)
    }

    private func animate(toCompact compact: Bool) {
        transition += 1
        if compact {
            fadeCorners(to: 0) { [weak self] in
                self?.content?.cornerCard.isHidden = true
                self?.resize(toCompact: true) {}
            }
        } else {
            resize(toCompact: false) { [weak self] in
                guard let card = self?.content?.cornerCard else { return }
                if card.isHidden {
                    card.alphaValue = 0
                    card.isHidden = false
                }
                self?.fadeCorners(to: 1) {}
            }
        }
    }

    private func fadeCorners(to alpha: CGFloat, then: @escaping @MainActor () -> Void) {
        run(for: Self.fadeDuration, { self.content?.cornerCard.animator().alphaValue = alpha }, then: then)
    }

    private func resize(toCompact compact: Bool, then: @escaping @MainActor () -> Void) {
        guard let window else { return }
        let frame = frame(of: window, compact: compact)
        guard frame != window.frame else { return then() }
        run(for: Self.resizeDuration, { window.animator().setFrame(frame, display: true) }, then: then)
    }

    private func run(for duration: TimeInterval, _ changes: () -> Void, then: @escaping @MainActor () -> Void) {
        let current = transition
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            changes()
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.transition == current else { return }
                then()
            }
        }
    }

    private func frame(of window: NSWindow, compact: Bool) -> NSRect {
        let content = NSRect(x: 0, y: 0, width: SettingsView.width, height: SettingsView.height(compact: compact))
        let height = window.frameRect(forContentRect: content).height
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        return SettingsWindowFrame.resized(window.frame, toHeight: height, in: visible)
    }

    func windowWillClose(_ notification: Notification) {
        transition += 1
        observation?.cancel()
        observation = nil
        window?.delegate = nil
        window = nil
        content = nil
        if NSApp.isActive, let previousApp, !previousApp.isTerminated {
            NSApp.yieldActivation(to: previousApp)
            previousApp.activate(from: .current)
        }
        previousApp = nil
    }
}

// The app has no main menu, so Command-W has to be handled here.
private final class SettingsWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers.subtracting(.capsLock) == .command, event.charactersIgnoringModifiers?.lowercased() == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
