import AppKit

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate, NSToolbarDelegate {
    static let shared = SettingsWindowController(store: .shared)

    private static let fadeDuration: TimeInterval = 0.12
    private static let resizeDuration: TimeInterval = 0.22

    private let store: SettingsStore
    private var window: NSWindow?
    private var content: SettingsView?
    private var observation: SettingsObservation?
    private var focus: FocusReturn?
    private(set) var tab = SettingsTab.general
    private var selectedAction: String?
    // Going back to a tab puts the window back where it was, unless it has been moved since.
    private var lastSwitch: (oldTop: CGFloat, newFrame: NSRect)?
    private var isCompact = false
    private var transition = 0

    init(store: SettingsStore) {
        self.store = store
    }

    func show() {
        focus = FocusReturn() ?? focus
        EditMenu.install()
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
        content.general.cornerCard.isHidden = isCompact
        let height = SettingsView.height(of: tab, compact: isCompact)
        content.setFrameSize(NSSize(width: SettingsView.width, height: height))
        content.show(tab, height: height)
        if tab == .actions { content.actions.select(selectedAction) }
        let window = SettingsWindow(contentRect: content.frame, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "capture settings"
        window.titlebarSeparatorStyle = .line
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .moveToActiveSpace
        window.autorecalculatesKeyViewLoop = true
        window.contentView = content
        window.toolbar = makeToolbar()
        window.toolbarStyle = .preference
        window.delegate = self
        if tab == .actions { window.initialFirstResponder = content.actions.list.table }
        if let screen = NSScreen.underCursor {
            let growth = SettingsView.height(of: .general, compact: false) - SettingsView.height(of: .general, compact: isCompact)
            let frame = SettingsWindowFrame.centered(window.frame.size, growingTo: window.frame.height + growth, in: screen.visibleFrame)
            window.setFrame(frame, display: false)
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
        guard tab == .general else { return }
        content?.stretchGeneralToWindow()
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            jump(toCompact: compact)
        } else {
            animate(toCompact: compact)
        }
    }

    func select(_ tab: SettingsTab) {
        guard tab != self.tab, let window, let content else { return }
        self.tab = tab
        transition += 1
        window.toolbar?.selectedItemIdentifier = tab.itemIdentifier
        content.closeIconPicker()

        let top = lastSwitch?.newFrame == window.frame ? lastSwitch?.oldTop : nil
        let frame = SettingsWindowFrame.resized(
            window.frame, toHeight: height(of: window, compact: isCompact), below: top ?? window.frame.maxY, in: visibleFrame(of: window)
        )
        lastSwitch = (window.frame.maxY, frame)

        content.general.cornerCard.alphaValue = 1
        content.general.cornerCard.isHidden = isCompact
        content.show(tab, height: SettingsView.height(of: tab, compact: isCompact))
        window.makeFirstResponder(tab == .actions ? content.actions.list.table : nil)
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return window.setFrame(frame, display: true) }
        let pane = content.pane(for: tab)
        pane.alphaValue = 0
        run(for: Self.resizeDuration, {
            window.animator().setFrame(frame, display: true)
            pane.animator().alphaValue = 1
        }, then: {})
    }

    private func jump(toCompact compact: Bool) {
        guard let window, let content else { return }
        transition += 1
        content.general.cornerCard.alphaValue = 1
        content.general.cornerCard.isHidden = compact
        window.setFrame(frame(of: window, compact: compact), display: true)
    }

    private func animate(toCompact compact: Bool) {
        transition += 1
        if compact {
            fadeCorners(to: 0) { [weak self] in
                self?.content?.general.cornerCard.isHidden = true
                self?.resize(toCompact: true) {}
            }
        } else {
            resize(toCompact: false) { [weak self] in
                guard let card = self?.content?.general.cornerCard else { return }
                if card.isHidden {
                    card.alphaValue = 0
                    card.isHidden = false
                }
                self?.fadeCorners(to: 1) {}
            }
        }
    }

    private func fadeCorners(to alpha: CGFloat, then: @escaping @MainActor () -> Void) {
        run(for: Self.fadeDuration, { self.content?.general.cornerCard.animator().alphaValue = alpha }, then: then)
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
        SettingsWindowFrame.resized(window.frame, toHeight: height(of: window, compact: compact), in: visibleFrame(of: window))
    }

    private func visibleFrame(of window: NSWindow) -> NSRect {
        (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
    }

    private func height(of window: NSWindow, compact: Bool) -> CGFloat {
        let content = NSRect(x: 0, y: 0, width: SettingsView.width, height: SettingsView.height(of: tab, compact: compact))
        return window.frameRect(forContentRect: content).height
    }

    private func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "settings")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsDisplayModeCustomization = false
        toolbar.selectedItemIdentifier = tab.itemIdentifier
        return toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { SettingsTab.allCases.map(\.itemIdentifier) }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }
    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let tab = SettingsTab(rawValue: identifier.rawValue) else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = tab.title
        item.image = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: nil)
        item.target = self
        item.action = #selector(chooseTab)
        return item
    }

    @objc private func chooseTab(_ item: NSToolbarItem) {
        if let tab = SettingsTab(rawValue: item.itemIdentifier.rawValue) { select(tab) }
    }

    func windowWillClose(_ notification: Notification) {
        transition += 1
        observation?.cancel()
        observation = nil
        content?.closeIconPicker()
        if tab == .actions { selectedAction = content?.actions.selectedID }
        lastSwitch = nil
        window?.delegate = nil
        window = nil
        content = nil
        focus?.restore()
        focus = nil
    }
}

private extension SettingsTab {
    var itemIdentifier: NSToolbarItem.Identifier { .init(rawValue) }
}

// The app has no File menu, so Command-W has to be handled here.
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
