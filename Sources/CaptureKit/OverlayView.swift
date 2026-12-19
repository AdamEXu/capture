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

    private static let loupeCells = 21
    private static let loupeCell: CGFloat = 6
    private static let loupeSize = CGFloat(loupeCells) * loupeCell
    private static let loupeGap: CGFloat = 20
    private static let readoutOffset = CGSize(width: 6.5, height: 2)
    private static let readoutLineHeight: CGFloat = 9
    private static let readoutBaseline: CGFloat = 7.5
    private static let readoutFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)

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
    private let tint = CALayer()
    private let border = CAShapeLayer()
    private let highlight = CALayer()
    private let loupe = CALayer()
    private let lens = CALayer()
    private let lensPixels = CALayer()
    private let lensContext: CGContext?
    private var readoutCursor: NSCursor?
    private var readoutKey: [Int]?
    private var loupeShown = false
    private var commandDown = NSEvent.modifierFlags.contains(.command)
    private var pointer: NSPoint?
    private var anchor: CGPoint?
    private var current = CGPoint.zero
    private var edge = CGPoint.zero
    private var hovered: PickableWindow?

    init(frozen: FrozenDisplay, delegate: OverlayViewDelegate) {
        self.frozen = frozen
        self.delegate = delegate
        pixelScale = CGFloat(frozen.image.width) / frozen.screen.frame.width
        lensContext = Self.lensContext(space: frozen.image.colorSpace) ?? Self.lensContext(space: nil)
        lensContext?.interpolationQuality = .none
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

        tint.backgroundColor = NSColor(white: 0.53, alpha: 0.25).cgColor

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
        lens.backgroundColor = NSColor(white: 0.15, alpha: 1).cgColor
        lens.cornerRadius = size / 2
        lens.masksToBounds = true
        lensPixels.frame = lens.bounds
        lensPixels.magnificationFilter = .nearest
        lensPixels.contentsGravity = .resize
        lens.addSublayer(lensPixels)
        lens.addSublayer(makeGrid())
        lens.addSublayer(makeReticle())
        let ring = CALayer()
        ring.frame = loupe.bounds
        ring.cornerRadius = size / 2
        ring.borderColor = NSColor.white.cgColor
        ring.borderWidth = 2
        loupe.addSublayer(lens)
        loupe.addSublayer(ring)

        for layer in [tint, border, highlight, loupe] {
            layer.contentsScale = pixelScale
            root.addSublayer(layer)
        }
        return root
    }

    private static func lensContext(space: CGColorSpace?) -> CGContext? {
        CGContext(
            data: nil, width: loupeCells, height: loupeCells, bitsPerComponent: 8, bytesPerRow: 0,
            space: space ?? CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
    }

    private func makeGrid() -> CALayer {
        let grid = CAShapeLayer()
        let size = Self.loupeSize
        let path = CGMutablePath()
        for i in 1..<Self.loupeCells {
            let offset = CGFloat(i) * Self.loupeCell
            path.move(to: CGPoint(x: offset, y: 0))
            path.addLine(to: CGPoint(x: offset, y: size))
            path.move(to: CGPoint(x: 0, y: offset))
            path.addLine(to: CGPoint(x: size, y: offset))
        }
        grid.frame = CGRect(x: 0, y: 0, width: size, height: size)
        grid.path = path
        grid.strokeColor = NSColor(white: 0.5, alpha: 0.18).cgColor
        grid.lineWidth = 1 / pixelScale
        return grid
    }

    private func makeReticle() -> CALayer {
        let cell = Self.loupeCell
        let origin = CGFloat(Self.loupeCells / 2) * cell
        let outer = CALayer()
        outer.frame = CGRect(x: origin - 2, y: origin - 2, width: cell + 4, height: cell + 4)
        outer.borderColor = NSColor(white: 0, alpha: 0.7).cgColor
        outer.borderWidth = 1
        let inner = CALayer()
        inner.frame = CGRect(x: 1, y: 1, width: cell + 2, height: cell + 2)
        inner.borderColor = NSColor.white.cgColor
        inner.borderWidth = 1
        outer.addSublayer(inner)
        return outer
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
        mode == .region ? readoutCursor ?? ScreenshotCursor.selection : ScreenshotCursor.window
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

    // A Command still held from the capture shortcut must not open the loupe; only a fresh press does.
    override func flagsChanged(with event: NSEvent) {
        let down = event.modifierFlags.contains(.command)
        if down != commandDown {
            loupeShown = down
            commandDown = down
            render()
        }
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
            tint.isHidden = false
            tint.frame = rect
            border.path = CGPath(rect: rect.insetBy(dx: -0.5, dy: -0.5), transform: nil)
        } else {
            tint.isHidden = true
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
            readoutCursor = nil
            readoutKey = nil
            return
        }
        let lines = if let selection {
            [Int((selection.width / pixelScale).rounded()), Int((selection.height / pixelScale).rounded())]
        } else {
            [points(current.x), points(current.y)]
        }
        let readoutSize = layoutReadout(at: pointer, values: lines)
        loupe.isHidden = !loupeShown
        if loupeShown {
            updateLens()
            layoutLoupe(at: pointer, clearing: readoutSize)
        }
    }

    private func updateLens() {
        guard let context = lensContext else { return }
        let cells = CGFloat(Self.loupeCells)
        let half = CGFloat(Self.loupeCells / 2)
        let sample = CGRect(x: current.x - half, y: current.y - half, width: cells, height: cells)
        let visible = sample.intersection(CGRect(x: 0, y: 0, width: frozen.image.width, height: frozen.image.height))
        context.clear(CGRect(x: 0, y: 0, width: cells, height: cells))
        if !visible.isNull, let crop = frozen.image.cropping(to: visible) {
            let x = visible.minX - sample.minX
            let y = sample.maxY - visible.maxY
            context.draw(crop, in: CGRect(x: x, y: y, width: visible.width, height: visible.height))
        }
        lensPixels.contents = context.makeImage()
    }

    private func points(_ pixels: CGFloat) -> Int {
        Int((pixels / pixelScale).rounded(.down))
    }

    // The readout is baked into the cursor image so WindowServer moves it with the hardware cursor;
    // a layer beside the cursor trails it by at least a frame.
    private func layoutReadout(at point: NSPoint, values: [Int]) -> CGSize {
        func line(_ text: String, _ color: CGColor) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: Self.readoutFont, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            ]))
        }
        let fills = values.map { line(String($0), NSColor.black.cgColor) }
        let halos = values.map { line(String($0), NSColor(white: 1, alpha: 0.62).cgColor) }
        let width = fills.map { CTLineGetTypographicBounds($0, nil, nil, nil) }.max() ?? 0
        let size = CGSize(
            width: ceil(width) + 1,
            height: ceil(Self.readoutBaseline + Self.readoutLineHeight * CGFloat(values.count - 1) + 2)
        )

        let offset = Self.readoutOffset
        let flipX = point.x + offset.width + size.width > bounds.maxX
        let flipY = point.y - offset.height - size.height < bounds.minY
        let key = values + [flipX ? 1 : 0, flipY ? 1 : 0]
        guard key != readoutKey else { return size }
        readoutKey = key

        let snap = { (value: CGFloat) in (value * self.pixelScale).rounded() / self.pixelScale }
        let text = CGRect(
            x: snap(flipX ? -offset.width - size.width : offset.width),
            y: snap(flipY ? offset.height : -offset.height - size.height),
            width: size.width, height: size.height
        )
        let base = ScreenshotCursor.selection
        let baseSize = base.image.size
        let baseRect = CGRect(
            x: -base.hotSpot.x, y: base.hotSpot.y - baseSize.height,
            width: baseSize.width, height: baseSize.height
        )
        let canvas = baseRect.union(text).integral
        let image = NSImage(size: canvas.size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.translateBy(x: -canvas.minX, y: -canvas.minY)
            base.image.draw(in: baseRect)
            context.textMatrix = .identity
            for (index, (fill, halo)) in zip(fills, halos).enumerated() {
                let baseline = text.maxY - Self.readoutBaseline - Self.readoutLineHeight * CGFloat(index)
                context.textPosition = CGPoint(x: text.minX + 1, y: baseline - 1)
                CTLineDraw(halo, context)
                context.textPosition = CGPoint(x: text.minX, y: baseline)
                CTLineDraw(fill, context)
            }
            return true
        }
        let cursor = NSCursor(image: image, hotSpot: NSPoint(x: -canvas.minX, y: canvas.maxY))
        readoutCursor = cursor
        cursor.set()
        return size
    }

    private func layoutLoupe(at point: NSPoint, clearing readoutSize: CGSize) {
        let size = Self.loupeSize
        let gap = Self.loupeGap
        let drop = Self.readoutOffset.height + readoutSize.height + 6
        var x = point.x + gap
        if x + size > bounds.maxX { x = point.x - gap - size }
        x = min(max(x, bounds.minX), bounds.maxX - size)
        var y = point.y - drop - size
        if y < bounds.minY { y = point.y + drop }
        y = min(max(y, bounds.minY), bounds.maxY - size)
        loupe.position = CGPoint(x: x.rounded(), y: y.rounded())
    }
}
