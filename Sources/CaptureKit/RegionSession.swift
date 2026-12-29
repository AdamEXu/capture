import AppKit

struct PickableWindow {
    let id: CGWindowID
    let frame: CGRect
}

@MainActor
final class RegionSession: OverlayViewDelegate {
    private let date: Date
    private let completion: (Capture?) -> Void
    private var panels: [OverlayPanel] = []
    private var windows: [PickableWindow]?
    private var mode = OverlayView.Mode.region
    private var finished = false
    var onPick: (() -> Void)?

    init(displays: [FrozenDisplay], date: Date, completion: @escaping (Capture?) -> Void) {
        self.date = date
        self.completion = completion
        panels = displays.map { OverlayPanel(display: $0, delegate: self) }
    }

    // False once a window is picked, although its image is still on the way.
    var isSelecting: Bool { !finished }

    func show() {
        for panel in panels {
            panel.onResignKey = { [weak self] in self?.checkStillKey() }
            panel.orderFrontRegardless()
        }
        let start = panelUnderMouse
        start.map(focus)
        (start?.overlay.activeCursor ?? ScreenshotCursor.selection).set()
    }

    func cancel() {
        finish(nil)
    }

    private var panelUnderMouse: OverlayPanel? {
        let point = NSEvent.mouseLocation
        return panels.first { NSMouseInRect(point, $0.frame, false) } ?? panels.first
    }

    private func focus(_ panel: OverlayPanel) {
        panel.makeKey()
        panel.makeFirstResponder(panel.overlay)
    }

    // Losing key to another app would otherwise leave a frozen screen up with no way to dismiss it.
    private func checkStillKey() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !finished, !panels.contains(where: \.isKeyWindow) else { return }
            finish(nil)
        }
    }

    private func finish(_ capture: Capture?) {
        guard !finished else { return }
        finished = true
        tearDown()
        completion(capture)
    }

    private func tearDown() {
        for panel in panels {
            panel.onResignKey = nil
            panel.orderOut(nil)
            panel.contentView = nil
        }
        panels = []
        NSCursor.arrow.set()
    }

    func overlayWantsFocus(_ view: OverlayView) {
        guard let panel = panels.first(where: { $0.overlay === view }), !panel.isKeyWindow else { return }
        focus(panel)
    }

    func overlayDidCancel() {
        finish(nil)
    }

    func overlayDidToggleMode() {
        mode = mode == .region ? .window : .region
        if mode == .window, windows == nil { windows = Self.pickableWindows() }
        for panel in panels { panel.overlay.mode = mode }
        panelUnderMouse?.overlay.activeCursor.set()
    }

    func overlay(_ view: OverlayView, didSelect pixelRect: CGRect) {
        let display = view.frozen
        guard let image = Self.copy(display.image, cropping: pixelRect) else { return finish(nil) }
        finish(Capture(image: image, scale: display.scale, screen: display.screen, date: date))
    }

    func overlay(_ view: OverlayView, didPick window: PickableWindow) {
        guard !finished else { return }
        finished = true
        let screen = view.frozen.screen
        tearDown()
        onPick?()
        Task { @MainActor in
            let shot = await ScreenGrabber.window(window.id)
            completion(shot.map { Capture(image: $0.image, scale: $0.scale, screen: screen, date: date) })
        }
    }

    func window(at point: NSPoint) -> PickableWindow? {
        windows?.first { $0.frame.contains(point) }
    }

    // CGWindowList is ordered front to back, which SCShareableContent does not guarantee.
    private static func pickableWindows() -> [PickableWindow] {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]],
              let primaryHeight = NSScreen.screens.first?.frame.height
        else { return [] }
        return info.compactMap { entry in
            guard entry[kCGWindowLayer] as? Int == 0,
                  (entry[kCGWindowAlpha] as? Double ?? 1) > 0,
                  let id = entry[kCGWindowNumber] as? CGWindowID,
                  let bounds = entry[kCGWindowBounds] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  rect.width > 1, rect.height > 1
            else { return nil }
            let frame = CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
            return PickableWindow(id: id, frame: frame)
        }
    }

    // A plain crop would keep the whole frozen display alive for as long as the result panel is up.
    private static func copy(_ image: CGImage, cropping rect: CGRect) -> CGImage? {
        guard let cropped = image.cropping(to: rect),
              let context = CGContext(
                  data: nil, width: cropped.width, height: cropped.height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              )
        else { return nil }
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: cropped.width, height: cropped.height))
        return context.makeImage()
    }
}

final class OverlayPanel: NSPanel {
    let overlay: OverlayView
    var onResignKey: (() -> Void)?

    init(display: FrozenDisplay, delegate: OverlayViewDelegate) {
        overlay = OverlayView(frozen: display, delegate: delegate)
        super.init(contentRect: display.screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = true
        hasShadow = false
        backgroundColor = .black
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = false
        acceptsMouseMovedEvents = true
        contentView = overlay
        setFrame(display.screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
}
