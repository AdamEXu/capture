import AppKit

@MainActor
final class PreviewPanel: NSObject {
    private enum Closing { case confirming, due, discarding }

    private static let confirmationTime: TimeInterval = 0.8
    // Slower types get this long before the drag carries a PNG instead.
    private static let dragWait: TimeInterval = 0.5

    let capture: Capture
    let view: PreviewView
    private let panel: KeyPanel
    private let displayID: CGDirectDisplayID?
    private let store: SettingsStore
    private let export: Exporter
    private let autoHides: Bool
    private let onLoss: (PreviewPanel, ExportFailure) -> Void
    private let onClose: (PreviewPanel) -> Void
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    private var settings: CaptureSettings
    private var observation: SettingsObservation?
    private(set) var disposition: CaptureDisposition
    private var hover = HoverRule()
    private var clickGuard = ClickGuard()
    private(set) var clock = AutoHideClock()
    private var hideTimer: Timer?
    private var closing: Closing?
    private var closeTimer: Timer?
    private var exportsInFlight = 0
    private var runningCommands: [ActionID] = []
    private var losses = ExportFailure()
    private var wasDraggedOut = false
    private var openMenu: NSMenu?
    private var isDragging = false
    private var closed = false
    private var dragFile: (saving: SavingSettings, file: PendingFile)?

    init(
        capture: Capture, store: SettingsStore,
        disposition: CaptureDisposition = CaptureDisposition(), autoHides: Bool = true,
        export: @escaping Exporter = ImageExport.perform,
        onLoss: @escaping (PreviewPanel, ExportFailure) -> Void = { _, _ in },
        onClose: @escaping (PreviewPanel) -> Void
    ) {
        self.capture = capture
        self.store = store
        self.disposition = disposition
        self.autoHides = autoHides
        self.export = export
        self.onLoss = onLoss
        self.onClose = onClose
        settings = store.settings
        displayID = capture.screen.displayID
        view = PreviewView(
            image: capture.image,
            imageSize: PreviewLayout.thumbnailSize(pixelWidth: capture.image.width, pixelHeight: capture.image.height, scale: capture.scale),
            metrics: .standard, settings: settings, mode: .panel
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

    // The space the preview covers while hovered, so its neighbours never overlap its buttons.
    var footprint: CGRect { anchored(view.intrinsicContentSize) }

    func place(avoiding others: [CGRect] = []) {
        guard let visible = NSScreen.resolving(displayID: displayID)?.visibleFrame else { return }
        let corner = PreviewStack.bottomRight(for: view.intrinsicContentSize, in: visible, avoiding: others)
        panel.setFrameOrigin(NSPoint(x: corner.x - panel.frame.width, y: corner.y))
    }

    func show() {
        hover.park(at: pointer())
        if autoHides { clock.start(after: settings.hideDelay.interval, at: Self.now) }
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
        close(exporting: disposition.requestOnReplacement(store.settings))
    }

    func saveBeforeQuit() {
        close(exporting: disposition.saveRequestOnQuit(store.settings))
    }

    func holdForAlert(_ held: Bool) {
        if held {
            pauseHiding(for: .alert)
        } else {
            resumeHiding(from: .alert)
        }
    }

    func screensDidChange(avoiding others: [CGRect]) {
        place(avoiding: others)
        hover.park(at: pointer())
        pointerMoved()
    }

    func perform(_ id: ActionID) {
        guard !closed, !runningCommands.contains(id), let action = settings.action(id) else { return }
        let full = settings.request(for: action)
        guard !full.isEmpty else {
            if action.discards { close() }
            return
        }
        let request = disposition.remaining(of: full)
        if !request.isEmpty { exportNow(request) }
        if action.discards {
            closing = .discarding
            closeTimer?.invalidate()
        }
        if request.command == nil { confirm(full) }
        panel.releaseKey()
        closeIfDone()
    }

    private func confirm(_ request: ExportRequest) {
        if settings.closesAfterExport, !request.isCommandOnly { closeAfterConfirming(request.action) }
        view.showConfirmation(for: request.action)
    }

    func confirmationEnded() {
        guard closing == .confirming else { return }
        closing = .due
        closeIfDone()
    }

    private func exportNow(_ request: ExportRequest) {
        disposition.began(request)
        exportsInFlight += 1
        if request.command != nil, !closed {
            runningCommands.append(request.action)
            pauseHiding(for: .command)
            showRunningCommands()
        }
        export(request, capture) { self.exportEnded(request, failure: $0) }
    }

    private func exportEnded(_ request: ExportRequest, failure: ExportFailure?) {
        exportsInFlight -= 1
        disposition.ended(request, failure)
        if closed {
            if request.exports.contains(.save) { losses.save = failure?.save }
            if request.exports.contains(.copy) { losses.copy = failure?.copy }
            if request.command != nil {
                losses.command = failure?.command
                losses.wasStopped = failure?.wasStopped == true
            }
            if exportsInFlight == 0, !losses.isEmpty, !wasDraggedOut { onLoss(self, losses) }
            return
        }
        if disposition.hasFailed {
            pauseHiding(for: .failure)
        } else {
            resumeHiding(from: .failure)
        }
        if request.command != nil {
            runningCommands.removeAll { $0 == request.action }
            if runningCommands.isEmpty { resumeHiding(from: .command) }
            showRunningCommands()
            if failure == nil { confirm(request) }
        }
        guard let failure else { return closeIfDone() }
        if failure.command == nil {
            for action in settings.actions where !failure.exports.isDisjoint(with: action.exports) {
                view.cancelConfirmation(for: action.id)
            }
        }
        cancelClosing()
    }

    private func showRunningCommands() {
        view.showBusy(runningCommands.last.map { settings.action($0)?.title ?? "" })
    }

    private func close(exporting request: ExportRequest?) {
        guard !closed else { return }
        close()
        if let request { exportNow(request) }
    }

    private func closeAfterConfirming(_ action: ActionID) {
        guard closing != .discarding else { return }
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
        guard closing == .due || closing == .discarding, exportsInFlight == 0, openMenu == nil, !isDragging else { return }
        close()
    }

    private func cancelClosing() {
        guard closing != nil else { return }
        closing = nil
        closeTimer?.invalidate()
        view.setRevealed(hover.isHovered)
    }

    func timeRanOut() {
        let settings = store.settings
        close(exporting: disposition.requestOnTimeout(settings.request(for: settings.resolvedTimeoutAction)))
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
            if settings.saving.type != .png { prepareDragFile() }
        } else {
            resumeHiding(from: .hover)
        }
        if closing == nil { view.setRevealed(hover.isHovered) }
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for group in settings.actionGroups {
            for action in group {
                let item = NSMenuItem(title: action.title, action: #selector(performMenuItem), keyEquivalent: "")
                item.representedObject = action.id
                item.image = action.image
                item.target = self
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }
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
        offerAccessibilityActions()
    }

    private func offerAccessibilityActions() {
        view.thumbnail.cell?.setAccessibilityCustomActions(settings.actions.map { action in
            NSAccessibilityCustomAction(name: action.title) { [weak self] in
                self?.perform(action.id)
                return true
            }
        })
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
        if new.actions != old.actions {
            view.actions = new.actions
            offerAccessibilityActions()
        }
        if new.corners != old.corners {
            view.corners = new.corners
            hover.park(at: pointer())
        }
        if !new.closesAfterExport, closing != .discarding { cancelClosing() }
        guard autoHides, new.hideDelay != old.hideDelay else { return }
        if new.hideDelay == .immediately, !disposition.hasFailed {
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
        if let action = item.representedObject as? ActionID { perform(action) }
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
            wasDraggedOut = true
            DispatchQueue.main.async { self.close() }
        } else {
            resumeHiding(from: .drag)
            pointerMoved()
            closeIfDone()
        }
    }

    @discardableResult
    private func prepareDragFile() -> PendingFile {
        let saving = settings.saving
        if let dragFile, dragFile.saving == saving { return dragFile.file }
        let file = ImageExport.prepareDragFile(capture, saving)
        dragFile = (saving, file)
        return file
    }

    private func makeDragItem() -> NSPasteboardItem? {
        let isPNG = settings.saving.type == .png
        if let file = prepareDragFile().wait(atMost: isPNG ? .infinity : Self.dragWait) { return file.pasteboardItem }
        dragFile = nil
        guard !isPNG else { return nil }
        var png = settings.saving
        png.choose(.png)
        return ImageExport.prepareDragFile(capture, png).wait()?.pasteboardItem
    }
}

// Liquid Glass loses its bright rim unless its window has key appearance, and this panel stays
// non-key so the frontmost app keeps typing focus. Overriding AppKit's private `hasKeyAppearance`
// changes drawing only; keyboard focus still follows real key status.
private final class KeyPanel: NSPanel {
    var onContextClick: ((NSEvent) -> Void)?
    var onShortcut: ((ActionID) -> Void)?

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
