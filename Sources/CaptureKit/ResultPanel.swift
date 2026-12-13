import AppKit

@MainActor
final class ResultPanel: NSObject {
    private static let thumbnailBounds = CGSize(width: 220, height: 140)
    private static let margin: CGFloat = 16

    let capture: Capture
    private let panel: KeyPanel
    private let onClose: (ResultPanel) -> Void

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
        panel.becomesKeyOnlyIfNeeded = false
        panel.animationBehavior = .none
        panel.isMovableByWindowBackground = true
        let (content, size) = makeContent()
        panel.contentView = content
        panel.setContentSize(size)
    }

    func show() {
        let visible = capture.screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: visible.minX + Self.margin, y: visible.minY + Self.margin))
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel.orderOut(nil)
        panel.contentView = nil
        onClose(self)
    }

    private func makeContent() -> (NSView, CGSize) {
        let thumbnail = NSImageView(image: NSImage(cgImage: capture.image, size: .zero))
        thumbnail.imageScaling = .scaleProportionallyUpOrDown
        thumbnail.wantsLayer = true
        thumbnail.layer?.cornerRadius = 8
        thumbnail.layer?.cornerCurve = .continuous
        thumbnail.layer?.masksToBounds = true
        let size = thumbnailSize()
        thumbnail.widthAnchor.constraint(equalToConstant: size.width).isActive = true
        thumbnail.heightAnchor.constraint(equalToConstant: size.height).isActive = true
        thumbnail.setAccessibilityLabel("Capture preview")

        let copy = button("Copy", action: #selector(copyImage), key: "c", modifiers: .command)
        let save = button("Save", action: #selector(saveImage), key: "s", modifiers: .command)
        let discard = button("", action: #selector(discard), key: "\u{1b}", modifiers: [])
        discard.image = Self.closeIcon()
        discard.imagePosition = .imageOnly
        discard.setAccessibilityLabel("Discard")
        discard.toolTip = "Discard (Esc)"
        copy.toolTip = "Copy (⌘C)"
        save.toolTip = "Save to Desktop (⌘S)"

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

    private func thumbnailSize() -> CGSize {
        let bounds = Self.thumbnailBounds
        let width = CGFloat(capture.image.width) / capture.scale
        let height = CGFloat(capture.image.height) / capture.scale
        let fit = min(bounds.width / width, bounds.height / height, 1)
        return CGSize(width: max((width * fit).rounded(), 24), height: max((height * fit).rounded(), 24))
    }

    private func button(_ title: String, action: Selector, key: String, modifiers: NSEvent.ModifierFlags) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .glass
        button.keyEquivalent = key
        button.keyEquivalentModifierMask = modifiers
        return button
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
