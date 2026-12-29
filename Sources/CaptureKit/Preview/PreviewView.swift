import AppKit

@MainActor
final class PreviewView: NSView {
    enum Mode { case panel, sample }

    private struct Pose: Equatable {
        var panel: CGSize
        // Distance from the image's bottom right corner to the panel's, which stays put on screen.
        var trailing: CGSize

        init(_ layout: PreviewLayout) {
            panel = layout.panelFrame.size
            trailing = CGSize(width: layout.panelFrame.maxX - layout.imageFrame.maxX, height: layout.panelFrame.maxY - layout.imageFrame.maxY)
        }

        func moved(toward other: Pose, by amount: CGFloat) -> Pose {
            func blend(_ start: CGFloat, _ end: CGFloat, step: CGFloat) -> CGFloat {
                ((start + (end - start) * amount) / step).rounded() * step
            }
            var pose = self
            pose.panel.width = blend(panel.width, other.panel.width, step: 1)
            pose.panel.height = blend(panel.height, other.panel.height, step: 1)
            pose.trailing.width = blend(trailing.width, other.trailing.width, step: 0.5)
            pose.trailing.height = blend(trailing.height, other.trailing.height, step: 0.5)
            return pose
        }
    }

    private struct PlacedButton {
        let button: PreviewLayout.Button
        let panel: CGSize
        let view: PreviewButton
        var startAlpha: CGFloat = 0
        var endAlpha: CGFloat = 1

        func origin(in size: CGSize) -> CGPoint {
            CGPoint(
                x: button.corner.isLeft ? button.frame.minX : size.width - panel.width + button.frame.minX,
                y: button.corner.isTop ? button.frame.minY : size.height - panel.height + button.frame.minY
            )
        }
    }

    private struct Transition {
        let start: TimeInterval
        let from: Pose
        let to: Pose
        let link: CADisplayLink
        let deadline: Timer
    }

    private static let duration: TimeInterval = 0.2

    var actions: [PreviewAction] {
        didSet {
            for item in placed {
                if let action = action(item.button.action) { item.view.action = action }
            }
        }
    }
    var corners: CornerActions {
        didSet {
            guard corners != oldValue else { return }
            invalidateIntrinsicContentSize()
            update(animated: true)
        }
    }
    var onAction: ((ActionID) -> Void)?
    var canPress: ((PreviewCorner) -> Bool)?
    var onPointer: (() -> Void)?
    var onResize: ((CGSize) -> Void)?
    var onLayoutBegan: (() -> Void)?
    var onLayoutSettled: (() -> Void)?

    let thumbnail: ThumbnailView
    private(set) var isRevealed = false
    private let imageSize: CGSize
    private let pictureSize: CGSize
    private let metrics: PreviewMetrics
    private let mode: Mode
    private let tone: ButtonTone
    private let glass = NSGlassEffectView()
    private let hairline: HairlineView
    private var pose: Pose
    private var placed: [PlacedButton] = []
    private var transition: Transition?
    private(set) var busyBadge: BusyBadge?

    init(image: CGImage, imageSize: CGSize, metrics: PreviewMetrics, settings: CaptureSettings, mode: Mode) {
        self.imageSize = imageSize
        pictureSize = PreviewLayout.pictureSize(in: imageSize, pixelWidth: image.width, pixelHeight: image.height)
        self.metrics = metrics
        actions = settings.actions
        corners = settings.corners
        self.mode = mode
        tone = ImageBrightness.tone(for: image)
        let pictureRadius = min(metrics.imageRadius, pictureSize.width / 2, pictureSize.height / 2)
        thumbnail = ThumbnailView(image: NSImage(cgImage: image, size: .zero), cornerRadius: pictureRadius)
        hairline = HairlineView(cornerRadius: pictureRadius)
        pose = Pose(PreviewLayout.resting(image: imageSize, metrics: metrics))
        super.init(frame: CGRect(origin: .zero, size: pose.panel))
        // The window shadow follows this clip; from the glass alone it is sometimes cast with square corners.
        wantsLayer = true
        layer?.cornerRadius = metrics.outerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = mode == .panel
        glass.cornerRadius = metrics.outerRadius
        addSubview(glass)
        addSubview(thumbnail)
        addSubview(hairline)
        if mode == .panel {
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        } else {
            thumbnail.cell?.setAccessibilityElement(false)
            update(animated: false)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize { hoveredLayout.panelFrame.size }

    var restingSize: CGSize { restingLayout.panelFrame.size }

    var panelSize: CGSize { pose.panel }

    var targetButtons: [PreviewLayout.Button] { targetLayout.buttons }

    func setRevealed(_ revealed: Bool) {
        guard revealed != isRevealed else { return }
        isRevealed = revealed
        update(animated: true)
    }

    func showConfirmation(for action: ActionID) {
        for item in placed where item.button.action == action { item.view.showConfirmation() }
    }

    func cancelConfirmation(for action: ActionID) {
        for item in placed where item.button.action == action { item.view.cancelConfirmation() }
    }

    func showBusy(_ title: String?) {
        guard let title else {
            busyBadge?.dismiss()
            busyBadge = nil
            return
        }
        let badge = busyBadge ?? BusyBadge(tone: tone)
        badge.title = title
        guard busyBadge == nil else { return }
        busyBadge = badge
        addSubview(badge)
        place()
        badge.present()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        mode == .sample ? nil : super.hitTest(point)
    }

    override func mouseEntered(with event: NSEvent) { onPointer?() }
    override func mouseMoved(with event: NSEvent) { onPointer?() }
    override func mouseExited(with event: NSEvent) { onPointer?() }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { finish() }
    }

    override func layout() {
        super.layout()
        place()
    }

    private func action(_ id: ActionID) -> PreviewAction? {
        actions.first { $0.id == id }
    }

    private var restingLayout: PreviewLayout { PreviewLayout.resting(image: imageSize, metrics: metrics) }

    private var hoveredLayout: PreviewLayout { PreviewLayout.hovered(image: imageSize, corners: corners, metrics: metrics) }

    private var targetLayout: PreviewLayout { isRevealed || mode == .sample ? hoveredLayout : restingLayout }

    private func update(animated: Bool) {
        let target = targetLayout
        let end = Pose(target)
        stopTransition()
        retarget(buttons: target)
        let moves = end != pose
        if moves { onLayoutBegan?() }
        guard animated, let window, window.isVisible else {
            finish(at: end)
            return
        }
        if moves && NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            placed.removeAll { item in
                if item.endAlpha == 0 { item.view.removeFromSuperview() }
                return item.endAlpha == 0
            }
            setPose(end)
        }
        let link = displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        // A display link stops while its window is covered, so a timer makes sure the end state is always reached.
        let deadline = Timer(timeInterval: Self.duration + 0.1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish() }
        }
        RunLoop.main.add(deadline, forMode: .common)
        transition = Transition(start: CACurrentMediaTime(), from: pose, to: end, link: link, deadline: deadline)
    }

    private func retarget(buttons layout: PreviewLayout) {
        for index in placed.indices {
            placed[index].startAlpha = placed[index].view.alphaValue
            placed[index].endAlpha = layout.buttons.contains(placed[index].button) ? 1 : 0
        }
        for button in layout.buttons where !placed.contains(where: { $0.button == button }) {
            guard let action = action(button.action) else { continue }
            let view = PreviewButton(action: action, tone: button.onBand ? nil : tone, metrics: metrics)
            view.alphaValue = 0
            if mode == .panel {
                view.enable(
                    canPress: { [weak self] in self?.canPress?(button.corner) == true },
                    onPress: { [weak self] in self?.onAction?(button.action) }
                )
            }
            addSubview(view)
            placed.append(PlacedButton(button: button, panel: layout.panelFrame.size, view: view))
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let transition else { return }
        let elapsed = (link.targetTimestamp - transition.start) / Self.duration
        guard elapsed < 1 else {
            finish()
            return
        }
        let linear = max(elapsed, 0)
        let amount = linear * linear * (3 - 2 * linear)
        let moves = transition.from != transition.to
        for item in placed {
            // While the panel moves, buttons show only in the half where the image is clear of them.
            let fade = !moves ? amount : item.endAlpha == 0 ? min(amount * 2, 1) : max(amount * 2 - 1, 0)
            item.view.alphaValue = item.startAlpha + (item.endAlpha - item.startAlpha) * fade
        }
        setPose(transition.from.moved(toward: transition.to, by: amount))
    }

    private func finish() {
        guard let transition else { return }
        stopTransition()
        finish(at: transition.to)
    }

    private func finish(at end: Pose) {
        for item in placed {
            item.view.alphaValue = item.endAlpha
            if item.endAlpha == 0 { item.view.removeFromSuperview() }
        }
        placed.removeAll { $0.endAlpha == 0 }
        setPose(end)
        onLayoutSettled?()
    }

    private func stopTransition() {
        transition?.link.invalidate()
        transition?.deadline.invalidate()
        transition = nil
    }

    private func setPose(_ new: Pose) {
        let resized = new.panel != pose.panel
        pose = new
        if resized { onResize?(new.panel) }
        place()
    }

    private func place() {
        let panel = CGRect(
            x: bounds.width - pose.panel.width, y: bounds.height - pose.panel.height,
            width: pose.panel.width, height: pose.panel.height
        )
        glass.frame = panel
        let box = CGRect(
            x: panel.maxX - pose.trailing.width - imageSize.width, y: panel.maxY - pose.trailing.height - imageSize.height,
            width: imageSize.width, height: imageSize.height
        )
        thumbnail.hitFrame = box
        thumbnail.frame = CGRect(
            x: box.minX + (box.width - pictureSize.width).rounded(.down) / 2,
            y: box.minY + (box.height - pictureSize.height).rounded(.down) / 2,
            width: pictureSize.width, height: pictureSize.height
        )
        hairline.frame = thumbnail.frame
        busyBadge?.setFrameOrigin(NSPoint(x: (box.midX - BusyBadge.size / 2).rounded(), y: (box.midY - BusyBadge.size / 2).rounded()))
        for item in placed {
            let origin = item.origin(in: pose.panel)
            item.view.frame = CGRect(origin: CGPoint(x: panel.minX + origin.x, y: panel.minY + origin.y), size: item.button.frame.size)
        }
    }
}

private final class HairlineView: NSView {
    init(cornerRadius: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.5
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        layer?.borderColor = dark ? CGColor(gray: 1, alpha: 0.2) : CGColor(gray: 0, alpha: 0.42)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class ThumbnailView: NSImageView, NSDraggingSource {
    private static let dragThreshold: CGFloat = 4

    var onPress: (() -> Void)?
    var dragItem: (() -> NSPasteboardItem?)?
    var onDragBegan: (() -> Void)?
    var onDragEnded: ((_ dropped: Bool) -> Void)?
    // A very thin picture stays easy to grab: the whole box around it starts a drag.
    var hitFrame = CGRect.zero
    private var press: (event: NSEvent, location: CGPoint)?

    convenience init(image: NSImage, cornerRadius: CGFloat) {
        self.init(image: image)
        imageScaling = .scaleAxesIndependently
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        setAccessibilityLabel("Capture preview")
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        hitFrame.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        press = (event, NSEvent.mouseLocation)
        onPress?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let press else { return }
        // The window can resize under a still pointer, so distance is measured on screen.
        let point = NSEvent.mouseLocation
        guard hypot(point.x - press.location.x, point.y - press.location.y) >= Self.dragThreshold else { return }
        self.press = nil
        guard let item = dragItem?() else { return }
        let dragging = NSDraggingItem(pasteboardWriter: item)
        dragging.setDraggingFrame(bounds, contents: dragImage())
        beginDraggingSession(with: [dragging], event: press.event, source: self)
        onDragBegan?()
    }

    override func mouseUp(with event: NSEvent) {
        press = nil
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
        onDragEnded?(operation != [])
    }
}
