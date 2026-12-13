import AppKit
import QuartzCore

@MainActor
protocol OverlayViewDelegate: AnyObject {
    func overlay(_ view: OverlayView, didSelect pixelRect: CGRect)
    func overlay(_ view: OverlayView, didPick window: PickableWindow)
    func overlayDidCancel()
    func overlayDidToggleMode()
    func overlayWantsFocus(_ view: OverlayView)
    func window(at point: NSPoint) -> PickableWindow?
}

final class OverlayView: NSView {
    enum Mode { case region, window }

    private static let loupeCells = 15
    private static let loupeCell: CGFloat = 8
    private static let loupeSize = CGFloat(loupeCells) * loupeCell
    private static let gap: CGFloat = 18

    let frozen: FrozenDisplay
    var mode = Mode.region {
        didSet {
            anchor = nil
            hovered = mode == .window ? pointer.flatMap { delegate?.window(at: global($0)) } : nil
            render()
            window?.invalidateCursorRects(for: self)
        }
    }

    private weak var delegate: OverlayViewDelegate?
    private let pixelScale: CGFloat
    private let dim = CAShapeLayer()
    private let border = CAShapeLayer()
    private let highlight = CALayer()
    private let loupe = CALayer()
    private let lens = CALayer()
    private let badge = CALayer()
    private let badgeText = CATextLayer()
    private var pointer: NSPoint?
    private var anchor: CGPoint?
    private var current = CGPoint.zero
    private var edge = CGPoint.zero
    private var hovered: PickableWindow?

    init(frozen: FrozenDisplay, delegate: OverlayViewDelegate) {
        self.frozen = frozen
        self.delegate = delegate
        pixelScale = CGFloat(frozen.image.width) / frozen.screen.frame.width
        super.init(frame: NSRect(origin: .zero, size: frozen.screen.frame.size))
        layer = makeLayers()
        wantsLayer = true
        let mouse = NSEvent.mouseLocation
        if NSMouseInRect(mouse, frozen.screen.frame, false) {
            pointer = NSPoint(x: mouse.x - frozen.screen.frame.minX, y: mouse.y - frozen.screen.frame.minY)
            current = pixel(at: pointer!)
            edge = pixelEdge(at: pointer!)
        }
        render()
    }

    required init?(coder: NSCoder) { nil }

    private func makeLayers() -> CALayer {
        let root = CALayer()
        root.contents = frozen.image
        root.contentsGravity = .resize
        root.contentsScale = pixelScale

        dim.fillColor = NSColor(white: 0, alpha: 0.4).cgColor
        dim.fillRule = .evenOdd

        border.fillColor = nil
        border.strokeColor = NSColor.white.cgColor
        border.lineWidth = 1

        highlight.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.3).cgColor
        highlight.borderColor = NSColor.systemBlue.withAlphaComponent(0.8).cgColor
        highlight.borderWidth = 1

        let size = Self.loupeSize
        loupe.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        loupe.anchorPoint = .zero
        loupe.shadowOpacity = 0.4
        loupe.shadowRadius = 6
        loupe.shadowOffset = CGSize(width: 0, height: -2)
        lens.frame = loupe.bounds
        lens.contents = frozen.image
        lens.magnificationFilter = .nearest
        lens.cornerRadius = size / 2
        lens.masksToBounds = true
        lens.borderColor = NSColor.white.cgColor
        lens.borderWidth = 2
        let center = CALayer()
        let cell = Self.loupeCell
        center.frame = CGRect(x: (size - cell) / 2 - 1, y: (size - cell) / 2 - 1, width: cell + 2, height: cell + 2)
        center.borderColor = NSColor.white.cgColor
        center.borderWidth = 1
        center.shadowOpacity = 1
        center.shadowRadius = 0.5
        center.shadowOffset = .zero
        loupe.addSublayer(lens)
        loupe.addSublayer(center)

        badge.backgroundColor = NSColor(white: 0, alpha: 0.75).cgColor
        badge.cornerRadius = 5
        badge.anchorPoint = .zero
        badgeText.contentsScale = pixelScale
        badgeText.alignmentMode = .center
        badge.addSublayer(badgeText)

        for layer in [dim, border, highlight, loupe, badge] {
            layer.contentsScale = pixelScale
            root.addSublayer(layer)
        }
        return root
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var activeCursor: NSCursor {
        mode == .region ? ScreenshotCursor.selection : ScreenshotCursor.window
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: activeCursor)
    }

    override func cursorUpdate(with event: NSEvent) {
        activeCursor.set()
    }

    override func mouseEntered(with event: NSEvent) {
        delegate?.overlayWantsFocus(self)
        activeCursor.set()
    }

    override func mouseExited(with event: NSEvent) {
        pointer = nil
        hovered = nil
        render()
    }

    override func mouseMoved(with event: NSEvent) {
        activeCursor.set()
        track(event)
    }

    override func mouseDown(with event: NSEvent) {
        track(event)
        switch mode {
        case .region:
            anchor = edge
            render()
        case .window:
            if let hovered { delegate?.overlay(self, didPick: hovered) }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        activeCursor.set()
        track(event)
    }

    override func mouseUp(with event: NSEvent) {
        track(event)
        guard mode == .region, let selection else {
            self.anchor = nil
            render()
            return
        }
        delegate?.overlay(self, didSelect: selection)
    }

    override func rightMouseDown(with event: NSEvent) {
        delegate?.overlayDidCancel()
    }

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case 53: delegate?.overlayDidCancel()
        case 49 where anchor == nil: delegate?.overlayDidToggleMode()
        default: break
        }
    }

    private func track(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        pointer = point
        current = pixel(at: point)
        edge = pixelEdge(at: point)
        if mode == .window { hovered = delegate?.window(at: global(point)) }
        render()
    }

    private func global(_ point: NSPoint) -> NSPoint {
        NSPoint(x: point.x + frozen.screen.frame.minX, y: point.y + frozen.screen.frame.minY)
    }

    private func pixelEdge(at point: NSPoint) -> CGPoint {
        let x = min(max((point.x * pixelScale).rounded(), 0), CGFloat(frozen.image.width))
        let y = min(max(((bounds.height - point.y) * pixelScale).rounded(), 0), CGFloat(frozen.image.height))
        return CGPoint(x: x, y: y)
    }

    private func pixel(at point: NSPoint) -> CGPoint {
        let x = min(max((point.x * pixelScale).rounded(.down), 0), CGFloat(frozen.image.width - 1))
        let y = min(max(((bounds.height - point.y) * pixelScale).rounded(.down), 0), CGFloat(frozen.image.height - 1))
        return CGPoint(x: x, y: y)
    }

    private var selection: CGRect? {
        guard let anchor else { return nil }
        let rect = CGRect(
            x: min(anchor.x, edge.x), y: min(anchor.y, edge.y),
            width: abs(anchor.x - edge.x), height: abs(anchor.y - edge.y)
        )
        return rect.width >= 1 && rect.height >= 1 ? rect : nil
    }

    private func viewRect(_ pixels: CGRect) -> CGRect {
        CGRect(
            x: pixels.minX / pixelScale, y: bounds.height - pixels.maxY / pixelScale,
            width: pixels.width / pixelScale, height: pixels.height / pixelScale
        )
    }

    private func render() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        if mode == .region, let selection {
            let rect = viewRect(selection)
            let path = CGMutablePath()
            path.addRect(bounds)
            path.addRect(rect)
            dim.path = path
            border.path = CGPath(rect: rect.insetBy(dx: -0.5, dy: -0.5), transform: nil)
        } else {
            dim.path = nil
            border.path = nil
        }

        if mode == .window, let hovered {
            highlight.isHidden = false
            highlight.frame = hovered.frame.offsetBy(dx: -frozen.screen.frame.minX, dy: -frozen.screen.frame.minY)
        } else {
            highlight.isHidden = true
        }

        guard mode == .region, let pointer else {
            loupe.isHidden = true
            badge.isHidden = true
            return
        }
        loupe.isHidden = false
        badge.isHidden = false
        updateLens()
        let text = if let selection {
            "\(Int(selection.width)) × \(Int(selection.height))"
        } else {
            "\(Int(current.x)), \(Int(current.y))"
        }
        layoutLoupe(at: pointer, text: text)
    }

    private func updateLens() {
        let width = CGFloat(frozen.image.width), height = CGFloat(frozen.image.height)
        let half = CGFloat(Self.loupeCells / 2)
        let cells = CGFloat(Self.loupeCells)
        lens.contentsRect = CGRect(
            x: (current.x - half) / width,
            y: (current.y - half) / height,
            width: cells / width,
            height: cells / height
        )
    }

    private func layoutLoupe(at point: NSPoint, text: String) {
        let attributed = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
        ])
        let textSize = attributed.size()
        let badgeSize = CGSize(width: ceil(textSize.width) + 12, height: ceil(textSize.height) + 6)
        badgeText.string = attributed
        badgeText.frame = CGRect(x: 0, y: 3, width: badgeSize.width, height: ceil(textSize.height))
        badge.bounds = CGRect(origin: .zero, size: badgeSize)

        let size = Self.loupeSize
        let stack = size + 6 + badgeSize.height
        var x = point.x + Self.gap
        if x + size > bounds.maxX { x = point.x - Self.gap - size }
        var y = point.y - Self.gap - stack
        if y < bounds.minY { y = point.y + Self.gap }
        badge.position = CGPoint(x: (x + (size - badgeSize.width) / 2).rounded(), y: y.rounded())
        loupe.position = CGPoint(x: x.rounded(), y: (y + badgeSize.height + 6).rounded())
    }
}
