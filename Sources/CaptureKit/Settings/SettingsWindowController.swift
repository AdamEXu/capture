import AppKit

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate, NSToolbarDelegate {
    static let shared = SettingsWindowController(store: .shared)

    private static let fadeDuration: TimeInterval = 0.12
    private static let resizeDuration: TimeInterval = 0.22

    private let store: SettingsStore
    private let tools: SavingTools
    // Replaceable, so that tests can have a short screen.
    var visibleFrame: (NSWindow) -> NSRect = { ($0.screen ?? NSScreen.main)?.visibleFrame ?? $0.frame }
    private var window: NSWindow?
    private var content: SettingsView?
    private var observation: SettingsObservation?
    private var focus: FocusReturn?
    private(set) var tab = SettingsTab.general
    private var selectedAction: String?
    // Shrinking puts the window back where it was before it had to move up, unless it has been moved since.
    private var resized: (top: CGFloat, frame: NSRect)?
    private var isResizing = false
    private var isCompact = false
    private var transition = 0

    init(store: SettingsStore, tools: SavingTools = SavingTools()) {
        self.store = store
        self.tools = tools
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
        let content = SettingsView(settings: settings, tools: tools) { [store] in store.update($0) }
        self.content = content
        content.general.cornerCard.isHidden = isCompact
        let height = content.height(of: tab, compact: isCompact)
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
        switch tab {
        case .general: break
        // Left alone, AppKit would select the whole name, and the next key would replace it.
        case .saving: window.initialFirstResponder = content
        case .actions: window.initialFirstResponder = content.actions.list.table
        }
        if let screen = NSScreen.underCursor {
            let growth = SettingsView.generalHeight(compact: false) - SettingsView.generalHeight(compact: isCompact)
            let frame = SettingsWindowFrame.centered(window.frame.size, growingTo: window.frame.height + growth, in: screen.visibleFrame)
            window.setFrame(frame, display: false)
            let fitted = self.frame(of: window, below: frame.maxY, showing: content)
            if fitted.height < frame.height { window.setFrame(fitted, display: false) }
        }
        content.onHeight = { [weak self] in self?.heightDidChange(of: $0) }
        observation = store.observe { [weak self] in self?.settingsDidChange($0) }
        self.window = window
        return window
    }

    private func settingsDidChange(_ settings: CaptureSettings) {
        content?.show(settings)
        let compact = settings.hideDelay == .immediately
        guard compact != isCompact else { return }
        isCompact = compact
        guard tab == .general else { return }
        isResizing = false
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
        window.toolbar?.selectedItemIdentifier = tab.itemIdentifier
        content.closeIconPicker()

        content.general.cornerCard.alphaValue = 1
        content.general.cornerCard.isHidden = isCompact
        content.show(tab, height: content.height(of: tab, compact: isCompact))
        let frame = nextFrame(of: window, showing: content)
        window.makeFirstResponder(tab == .actions ? content.actions.list.table : nil)
        let pane = content.pane(for: tab)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            pane.alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.resizeDuration
                pane.animator().alphaValue = 1
            }
        }
        resize(window, to: frame)
    }

    private func heightDidChange(of tab: SettingsTab) {
        guard tab == self.tab, tab != .general, let window, let content else { return }
        if tab == .saving { content.show(tab, height: content.height(of: tab, compact: isCompact)) }
        let target = isResizing ? resized?.frame : window.frame
        let frame = nextFrame(of: window, showing: content)
        if frame != target { resize(window, to: frame) }
    }

    private func nextFrame(of window: NSWindow, showing content: SettingsView) -> NSRect {
        let top = resized.flatMap { isResizing || $0.frame == window.frame ? $0.top : nil } ?? window.frame.maxY
        let frame = frame(of: window, below: top, showing: content)
        resized = (top, frame)
        return frame
    }

    private func frame(of window: NSWindow, below top: CGFloat, showing content: SettingsView) -> NSRect {
        let visible = visibleFrame(window)
        let height = height(of: window, compact: isCompact)
        if tab == .actions { content.actions.setScrolls(height > visible.height) }
        return SettingsWindowFrame.resized(window.frame, toHeight: min(height, visible.height), below: top, in: visible)
    }

    private func resize(_ window: NSWindow, to frame: NSRect) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, window.isVisible else {
            isResizing = false
            return window.setFrame(frame, display: true)
        }
        transition += 1
        isResizing = true
        run(for: Self.resizeDuration, { window.animator().setFrame(frame, display: true) }) { [weak self] in self?.isResizing = false }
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
        SettingsWindowFrame.resized(window.frame, toHeight: height(of: window, compact: compact), in: visibleFrame(window))
    }

    private func height(of window: NSWindow, compact: Bool) -> CGFloat {
        let content = NSRect(x: 0, y: 0, width: SettingsView.width, height: content?.height(of: tab, compact: compact) ?? 0)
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
        content?.actions.editor.command.reset()
        if tab == .actions { selectedAction = content?.actions.selectedID }
        resized = nil
        isResizing = false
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
