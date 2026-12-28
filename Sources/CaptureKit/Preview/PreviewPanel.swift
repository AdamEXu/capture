import AppKit

@MainActor
final class PreviewPanel: NSObject {
    private static let contentWidth: CGFloat = 220
    private static let margin: CGFloat = 16

    let capture: Capture
    private let panel: KeyPanel
    private let displayID: CGDirectDisplayID?
    private let store: SettingsStore
    private let onClose: (PreviewPanel) -> Void
    private var disposition = CaptureDisposition()
    private var closed = false
    private var dragFile: PendingFile?

    init(capture: Capture, store: SettingsStore, onClose: @escaping (PreviewPanel) -> Void) {
        self.capture = capture
        self.store = store
        displayID = capture.screen.displayID
        self.onClose = onClose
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
        let (content, size) = makeContent()
        panel.contentView = content
        panel.setContentSize(size)
    }

    func show() {
        place()
        panel.orderFrontRegardless()
    }

    func close() {
        guard !closed else { return }
        closed = true
        panel.orderOut(nil)
        panel.contentView = nil
        onClose(self)
    }

    func resolveForReplacement() {
        ImageExport.perform(disposition.exportsOnReplacement, for: capture)
        close()
    }

    func screensDidChange() {
        place()
    }

    private func place() {
        guard let visible = NSScreen.resolving(displayID: displayID)?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: visible.maxX - Self.margin - panel.frame.width, y: visible.minY + Self.margin))
    }

    private func makeContent() -> (NSView, CGSize) {
        let thumbnail = ThumbnailView(image: NSImage(cgImage: capture.image, size: .zero))
        thumbnail.onPress = { [weak self] in self?.prepareDragFile() }
        thumbnail.dragItem = { [weak self] in self?.makeDragItem() }
        thumbnail.onDrop = { [weak self] in DispatchQueue.main.async { self?.close() } }
        thumbnail.imageScaling = .scaleProportionallyUpOrDown
        thumbnail.wantsLayer = true
        thumbnail.layer?.cornerRadius = 8
        thumbnail.layer?.cornerCurve = .continuous
        thumbnail.layer?.masksToBounds = true
        let size = PreviewLayout.thumbnailSize(pixelWidth: capture.image.width, pixelHeight: capture.image.height, scale: capture.scale)
        thumbnail.widthAnchor.constraint(equalToConstant: size.width).isActive = true
        thumbnail.heightAnchor.constraint(equalToConstant: size.height).isActive = true
        thumbnail.setAccessibilityLabel("Capture preview")

        let copy = GlassButton.make(title: "Copy", target: self, action: #selector(copyImage), key: "c", modifiers: .command)
        let save = GlassButton.make(title: "Save", target: self, action: #selector(saveImage), key: "s", modifiers: .command)
        let discard = GlassButton.make(image: Self.closeIcon(), target: self, action: #selector(discard), key: "\u{1b}", modifiers: [])
        discard.control.setAccessibilityLabel("Discard")
        discard.control.toolTip = "Discard (Esc)"
        copy.control.toolTip = "Copy (⌘C)"
        save.control.toolTip = "Save to Desktop (⌘S)"

        let actions = NSStackView(views: [copy.view, save.view])
        actions.spacing = 8
        actions.addView(discard.view, in: .trailing)
        actions.widthAnchor.constraint(equalToConstant: Self.contentWidth).isActive = true

        let stack = NSStackView(views: [thumbnail, actions])
        stack.orientation = .vertical
        stack.spacing = 10
        stack.alignment = .centerX
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        stack.widthAnchor.constraint(equalToConstant: Self.contentWidth + 20).isActive = true

        let glass = NSGlassEffectView()
        glass.cornerRadius = 20
        glass.contentView = stack
        return (glass, stack.fittingSize)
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

    // Lucide "x", drawn so the panel does not load the SF Symbols catalog.
    private static func closeIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: true) { rect in
            let scale = rect.width / 24
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 18 * scale, y: 6 * scale))
            path.line(to: NSPoint(x: 6 * scale, y: 18 * scale))
            path.move(to: NSPoint(x: 6 * scale, y: 6 * scale))
            path.line(to: NSPoint(x: 18 * scale, y: 18 * scale))
            path.lineWidth = 2 * scale
            path.lineCapStyle = .round
            path.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Discard"
        return image
    }

    @objc private func copyImage() {
        ImageExport.copy(capture)
        disposition.copied = true
        close()
    }

    @objc private func saveImage() {
        ImageExport.save(capture)
        disposition.saved = true
        close()
    }

    @objc private func discard() {
        close()
    }
}

// `.glass` bezels draw flat and dimmed unless their window has key appearance, and this panel
// stays non-key so the frontmost app keeps typing focus. Overriding AppKit's private
// `hasKeyAppearance` changes drawing only; keyboard focus still follows real key status. If AppKit
// drops the selector, buttons fall back to NSGlassEffectView, which ignores key state.
private final class KeyPanel: NSPanel {
    static let canShowKeyAppearance = NSWindow.instancesRespond(to: NSSelectorFromString("hasKeyAppearance"))

    override var canBecomeKey: Bool { true }

    @objc func hasKeyAppearance() -> Bool { true }
}

@MainActor
private enum GlassButton {
    static func make(title: String = "", image: NSImage? = nil, target: AnyObject, action: Selector, key: String, modifiers: NSEvent.ModifierFlags) -> (view: NSView, control: NSButton) {
        let control = PressButton(title: title, target: target, action: action)
        control.image = image
        control.imagePosition = image == nil ? .noImage : .imageOnly
        control.keyEquivalent = key
        control.keyEquivalentModifierMask = modifiers
        if KeyPanel.canShowKeyAppearance {
            control.bezelStyle = .glass
            return (control, control)
        }
        control.isBordered = false
        control.contentTintColor = .labelColor
        control.widthAnchor.constraint(equalToConstant: control.intrinsicContentSize.width + 20).isActive = true
        control.heightAnchor.constraint(equalToConstant: 24).isActive = true
        let glass = NSGlassEffectView()
        glass.cornerRadius = 6
        glass.contentView = control
        return (glass, control)
    }
}

private final class PressButton: NSButton {
    override var needsPanelToBecomeKey: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class ThumbnailView: NSImageView, NSDraggingSource {
    private static let dragThreshold: CGFloat = 4

    var onPress: (() -> Void)?
    var dragItem: (() -> NSPasteboardItem?)?
    var onDrop: (() -> Void)?
    private var pressEvent: NSEvent?

    override var mouseDownCanMoveWindow: Bool { false }
    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        pressEvent = event
        onPress?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let press = pressEvent else { return }
        let start = press.locationInWindow, point = event.locationInWindow
        guard hypot(point.x - start.x, point.y - start.y) >= Self.dragThreshold else { return }
        pressEvent = nil
        guard let item = dragItem?() else { return }
        let dragging = NSDraggingItem(pasteboardWriter: item)
        dragging.setDraggingFrame(bounds, contents: dragImage())
        beginDraggingSession(with: [dragging], event: press, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        pressEvent = nil
    }

    private func dragImage() -> NSImage? {
        guard let image else { return nil }
        let radius = layer?.cornerRadius ?? 0
        return NSImage(size: bounds.size, flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).addClip()
            image.draw(in: rect)
            return true
        }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if operation != [] { onDrop?() }
    }
}
