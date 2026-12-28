import AppKit

@MainActor
final class PreviewPanel: NSObject {
    private enum Closing { case confirming, due }

    private static let margin: CGFloat = 16
    private static let confirmationTime: TimeInterval = 0.8

    let capture: Capture
    let view: PreviewView
    private let panel: KeyPanel
    private let displayID: CGDirectDisplayID?
    private let store: SettingsStore
    private let export: Exporter
    private let onClose: (PreviewPanel) -> Void
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    private var settings: CaptureSettings
    private var observation: SettingsObservation?
    private var disposition = CaptureDisposition()
    private var hover = HoverRule()
    private var clickGuard = ClickGuard()
    private var clock = AutoHideClock()
    private var hideTimer: Timer?
    private var closing: Closing?
    private var closeTimer: Timer?
    private var exportsInFlight = 0
    private var openMenu: NSMenu?
    private var isDragging = false
    private var closed = false
    private var dragFile: PendingFile?

    init(
        capture: Capture, store: SettingsStore,
        export: @escaping Exporter = ImageExport.perform,
        onClose: @escaping (PreviewPanel) -> Void
    ) {
        self.capture = capture
        self.store = store
        self.export = export
        self.onClose = onClose
        settings = store.settings
        displayID = capture.screen.displayID
        view = PreviewView(
            image: capture.image,
            imageSize: PreviewLayout.thumbnailSize(pixelWidth: capture.image.width, pixelHeight: capture.image.height, scale: capture.scale),
            metrics: .standard, corners: settings.corners, mode: .panel
        )
        panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        super.init()
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.allowsToolTipsWhenApplicationIsInactive = true
        panel.animationBehavior = .none
        panel.isMovableByWindowBackground = true
        panel.setContentSize(view.panelSize)
        panel.contentView = view
        panel.onContextClick = { [weak self] in self?.showMenu(for: $0) }
        panel.onShortcut = { [weak self] in self?.perform($0) }
        connectView()
        observation = store.observe { [weak self] in self?.settingsDidChange(to: $0) }
    }

    func show() {
        place()
        hover.park(at: pointer())
        clock.start(after: settings.hideDelay.interval, at: Self.now)
        scheduleHide()
        panel.orderFrontRegardless()
    }

    func close() {
        guard !closed else { return }
        closed = true
        observation?.cancel()
        hideTimer?.invalidate()
        closeTimer?.invalidate()
        openMenu?.cancelTracking()
        panel.orderOut(nil)
        panel.contentView = nil
        onClose(self)
    }

    func resolveForReplacement() {
        export(disposition.exportsOnReplacement, capture) { _ in }
        close()
    }

    func screensDidChange() {
        place()
        hover.park(at: pointer())
        pointerMoved()
    }

    func perform(_ action: PreviewAction) {
        guard !closed else { return }
        switch action {
        case .save:
            if !disposition.saved { exportNow(.save) }
        case .copy:
            exportNow(.copy)
        case .discard:
            close()
            return
        }
        if settings.closesAfterExport { closeAfterConfirming(action) }
        view.showConfirmation(for: action)
        panel.releaseKey()
    }

    func confirmationEnded() {
        guard closing != nil else { return }
        closing = .due
        closeIfDone()
    }

    private func exportNow(_ exports: ExportSet) {
        disposition.record(exports)
        exportsInFlight += 1
        export(exports, capture) { [weak self] failed in
            guard let self, !self.closed else { return }
            self.exportsInFlight -= 1
            guard !failed.isEmpty else { return self.closeIfDone() }
            self.disposition.retract(failed)
            for action in PreviewAction.allCases where !failed.isDisjoint(with: action.exports) {
                self.view.cancelConfirmation(for: action)
            }
            self.cancelClosing()
        }
    }

    private func closeAfterConfirming(_ action: PreviewAction) {
        closing = .confirming
        if settings.corners.assigned.contains(where: { $0.action == action }) { view.setRevealed(true) }
        closeTimer?.invalidate()
        let timer = Timer(timeInterval: Self.confirmationTime, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.confirmationEnded() }
        }
        RunLoop.main.add(timer, forMode: .common)
        closeTimer = timer
    }

    private func closeIfDone() {
        guard closing == .due, exportsInFlight == 0, openMenu == nil, !isDragging else { return }
        close()
    }

    private func cancelClosing() {
        guard closing != nil else { return }
        closing = nil
        closeTimer?.invalidate()
        view.setRevealed(hover.isHovered)
    }

    func timeRanOut() {
        guard !closed else { return }
        export(disposition.exportsOnTimeout(store.settings.timeoutAction), capture) { _ in }
        close()
    }

    func pointerMoved() {
        guard !closed, openMenu == nil, !isDragging else { return }
        let point = pointer()
        clickGuard.pointerMoved(to: point)
        let wasHovered = hover.isHovered
        hover.pointerMoved(to: point, resting: anchored(view.restingSize), hovered: anchored(view.intrinsicContentSize))
        guard hover.isHovered != wasHovered else { return }
        if hover.isHovered {
            pauseHiding(for: .hover)
        } else {
            resumeHiding(from: .hover)
        }
        if closing == nil { view.setRevealed(hover.isHovered) }
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for action in PreviewAction.allCases {
            let item = NSMenuItem(title: action.title, action: #selector(performMenuItem), keyEquivalent: "")
            item.representedObject = action
            item.image = NSImage(systemSymbolName: action.symbolName, accessibilityDescription: nil)
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: "")
        settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        settings.target = self
        menu.addItem(settings)
        return menu
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func connectView() {
        view.onAction = { [weak self] in self?.perform($0) }
        view.canPress = { [weak self] in self?.canPress($0) == true }
        view.onPointer = { [weak self] in self?.pointerMoved() }
        view.onResize = { [weak self] in self?.resize(to: $0) }
        view.onLayoutBegan = { [weak self] in self?.clickGuard.layoutBegan() }
        view.onLayoutSettled = { [weak self] in self?.layoutSettled() }
        view.thumbnail.onPress = { [weak self] in self?.prepareDragFile() }
        view.thumbnail.dragItem = { [weak self] in self?.makeDragItem() }
        view.thumbnail.onDragBegan = { [weak self] in self?.dragBegan() }
        view.thumbnail.onDragEnded = { [weak self] in self?.dragEnded(dropped: $0) }
        view.thumbnail.cell?.setAccessibilityCustomActions(PreviewAction.allCases.map { action in
            NSAccessibilityCustomAction(name: action.title) { [weak self] in
                self?.perform(action)
                return true
            }
        })
    }

    private func place() {
        guard let visible = NSScreen.resolving(displayID: displayID)?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: visible.maxX - Self.margin - panel.frame.width, y: visible.minY + Self.margin))
    }

    private func resize(to size: CGSize) {
        panel.setFrame(anchored(size), display: true)
    }

    private func anchored(_ size: CGSize) -> CGRect {
        CGRect(x: panel.frame.maxX - size.width, y: panel.frame.minY, width: size.width, height: size.height)
    }

    private func layoutSettled() {
        clickGuard.layoutSettled(pointer: pointer(), buttons: view.targetButtons.map { button in
            (button.corner, panel.convertToScreen(view.convert(button.frame, to: nil)))
        })
        if hover.isHovered { pointerMoved() }
    }

    private func canPress(_ corner: PreviewCorner) -> Bool {
        clickGuard.pointerMoved(to: pointer())
        return hover.isHovered && clickGuard.allows(corner)
    }

    private func settingsDidChange(to new: CaptureSettings) {
        let old = settings
        settings = new
        if new.corners != old.corners {
            view.corners = new.corners
            hover.park(at: pointer())
        }
        if !new.closesAfterExport { cancelClosing() }
        guard new.hideDelay != old.hideDelay else { return }
        if new.hideDelay == .immediately {
            timeRanOut()
        } else {
            clock.start(after: new.hideDelay.interval, at: Self.now)
            scheduleHide()
        }
    }

    private func pauseHiding(for reason: AutoHideClock.PauseReason) {
        clock.pause(for: reason, at: Self.now)
        scheduleHide()
    }

    private func resumeHiding(from reason: AutoHideClock.PauseReason) {
        clock.resume(from: reason, at: Self.now)
        scheduleHide()
    }

    private func scheduleHide() {
        hideTimer?.invalidate()
        hideTimer = nil
        guard !closed, let fireTime = clock.fireTime else { return }
        let timer = Timer(timeInterval: max(fireTime - Self.now, 0), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.timeRanOut() }
        }
        RunLoop.main.add(timer, forMode: .common)
        hideTimer = timer
    }

    private func showMenu(for event: NSEvent) {
        guard openMenu == nil else { return }
        let menu = makeMenu()
        openMenu = menu
        pauseHiding(for: .menu)
        NSMenu.popUpContextMenu(menu, with: event, for: view)
        openMenu = nil
        resumeHiding(from: .menu)
        pointerMoved()
        closeIfDone()
    }

    @objc private func performMenuItem(_ item: NSMenuItem) {
        if let action = item.representedObject as? PreviewAction { perform(action) }
    }

    @objc private func openSettings() {
        SettingsWindowController.shared.show()
    }

    private func dragBegan() {
        isDragging = true
        pauseHiding(for: .drag)
    }

    private func dragEnded(dropped: Bool) {
        isDragging = false
        if dropped {
            DispatchQueue.main.async { self.close() }
        } else {
            resumeHiding(from: .drag)
            pointerMoved()
            closeIfDone()
        }
    }

    private func prepareDragFile() {
        if dragFile == nil { dragFile = ImageExport.prepareDragFile(capture) }
    }

    private func makeDragItem() -> NSPasteboardItem? {
        prepareDragFile()
        guard let file = dragFile?.wait() else {
            dragFile = nil
            return nil
        }
        let item = NSPasteboardItem()
        item.setString(file.url.absoluteString, forType: .fileURL)
        item.setData(file.data, forType: .png)
        return item
    }
}

// Liquid Glass loses its bright rim unless its window has key appearance, and this panel stays
// non-key so the frontmost app keeps typing focus. Overriding AppKit's private `hasKeyAppearance`
// changes drawing only; keyboard focus still follows real key status.
private final class KeyPanel: NSPanel {
    var onContextClick: ((NSEvent) -> Void)?
    var onShortcut: ((PreviewAction) -> Void)?

    override var canBecomeKey: Bool { true }

    @objc func hasKeyAppearance() -> Bool { true }

    // Ordering out is the only public way to hand the keyboard back to the frontmost app.
    func releaseKey() {
        guard isKeyWindow else { return }
        orderOut(nil)
        orderFrontRegardless()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            onContextClick?(event)
        } else {
            super.sendEvent(event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        switch (event.charactersIgnoringModifiers, modifiers) {
        case ("c", .command): onShortcut?(.copy)
        case ("s", .command): onShortcut?(.save)
        case ("\u{1b}", []): onShortcut?(.discard)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    override func cancelOperation(_ sender: Any?) {
        onShortcut?(.discard)
    }
}
