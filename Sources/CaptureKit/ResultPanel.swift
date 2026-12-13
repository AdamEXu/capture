import AppKit

@MainActor
final class ResultPanel: NSObject {
    private static let thumbnailBounds = CGSize(width: 220, height: 140)
    private static let margin: CGFloat = 16

    let capture: Capture
    private let panel: KeyPanel
    private let onClose: (ResultPanel) -> Void
    private var dragFile: PendingFile?

    init(capture: Capture, onClose: @escaping (ResultPanel) -> Void) {
        self.capture = capture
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
        let visible = capture.screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: visible.maxX - Self.margin - panel.frame.width, y: visible.minY + Self.margin))
        panel.orderFrontRegardless()
    }

    func close() {
        panel.orderOut(nil)
        panel.contentView = nil
        onClose(self)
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
        let size = thumbnailSize()
        thumbnail.widthAnchor.constraint(equalToConstant: size.width).isActive = true
        thumbnail.heightAnchor.constraint(equalToConstant: size.height).isActive = true
        thumbnail.setAccessibilityLabel("Capture preview")

        let copy = GlassButton(title: "Copy", target: self, action: #selector(copyImage), key: "c", modifiers: .command)
        let save = GlassButton(title: "Save", target: self, action: #selector(saveImage), key: "s", modifiers: .command)
        let discard = GlassButton(image: Self.closeIcon(), target: self, action: #selector(discard), key: "\u{1b}", modifiers: [])
        discard.control.setAccessibilityLabel("Discard")
        discard.control.toolTip = "Discard (Esc)"
        copy.control.toolTip = "Copy (⌘C)"
        save.control.toolTip = "Save to Desktop (⌘S)"

        let actions = NSStackView(views: [copy, save])
        actions.spacing = 8
        actions.addView(discard, in: .trailing)
        actions.widthAnchor.constraint(equalToConstant: Self.thumbnailBounds.width).isActive = true

        let stack = NSStackView(views: [thumbnail, actions])
        stack.orientation = .vertical
        stack.spacing = 10
        stack.alignment = .centerX
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        stack.widthAnchor.constraint(equalToConstant: Self.thumbnailBounds.width + 20).isActive = true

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

    private func thumbnailSize() -> CGSize {
        let bounds = Self.thumbnailBounds
        let width = CGFloat(capture.image.width) / capture.scale
        let height = CGFloat(capture.image.height) / capture.scale
        let fit = min(bounds.width / width, bounds.height / height, 1)
        return CGSize(width: max((width * fit).rounded(), 24), height: max((height * fit).rounded(), 24))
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
        close()
    }

    @objc private func saveImage() {
        ImageExport.save(capture)
        close()
    }

    @objc private func discard() {
        close()
    }
}

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

// A `.glass` bezel flattens whenever its window is not key, and this panel stays non-key so the
// frontmost app keeps typing focus. NSGlassEffectView renders the same regardless of key state.
private final class GlassButton: NSGlassEffectView {
    private static let height: CGFloat = 24
    private static let padding: CGFloat = 10

    let control = PressButton()

    convenience init(title: String = "", image: NSImage? = nil, target: AnyObject, action: Selector, key: String, modifiers: NSEvent.ModifierFlags) {
        self.init(frame: .zero)
        control.title = title
        control.image = image
        control.imagePosition = image == nil ? .noImage : .imageOnly
        control.isBordered = false
        control.contentTintColor = .labelColor
        control.target = target
        control.action = action
        control.keyEquivalent = key
        control.keyEquivalentModifierMask = modifiers
        cornerRadius = 6
        contentView = control
        control.widthAnchor.constraint(equalToConstant: control.intrinsicContentSize.width + 2 * Self.padding).isActive = true
        control.heightAnchor.constraint(equalToConstant: Self.height).isActive = true
        if #available(macOS 27, *) { effectIsInteractive = true }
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
