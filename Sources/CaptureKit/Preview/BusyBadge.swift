import AppKit

final class BusyBadge: NSGlassEffectView {
    static let size: CGFloat = 30
    // Most commands are done before the badge is noticeable.
    private static let fadeIn: TimeInterval = 0.4
    private static let fadeOut: TimeInterval = 0.15

    private let spinner = NSProgressIndicator()

    var title = "" {
        didSet { spinner.setAccessibilityLabel("Running \(title)") }
    }

    init(tone: ButtonTone) {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.size, height: Self.size))
        cornerRadius = Self.size / 2
        appearance = NSAppearance(named: tone == .light ? .aqua : .darkAqua)
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.sizeToFit()
        spinner.setFrameOrigin(NSPoint(x: (Self.size - spinner.frame.width) / 2, y: (Self.size - spinner.frame.height) / 2))
        let content = BusyBadgeBackground(frame: bounds)
        content.addSubview(spinner)
        contentView = content
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func present() {
        spinner.startAnimation(nil)
        alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeIn
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().alphaValue = 1
        }
    }

    func dismiss() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeOut
            animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                self.spinner.stopAnimation(nil)
                self.removeFromSuperview()
            }
        }
    }
}

private final class BusyBadgeBackground: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = frame.width / 2
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = CircleControl.fill.cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
