import AppKit

@MainActor
final class PreviewButton: NSGlassEffectView {
    private static let confirmationDuration: TimeInterval = 1.2
    private static let widestIcon = 0.72

    var action: PreviewAction {
        didSet {
            guard action != oldValue else { return }
            describe()
            if action.symbolName != oldValue.symbolName, confirmation?.isValid != true { showIcon() }
        }
    }
    private let control: CircleControl
    private let iconScale: CGFloat
    private var confirmation: Timer?

    init(action: PreviewAction, tone: ButtonTone?, metrics: PreviewMetrics) {
        self.action = action
        iconScale = metrics.iconScale
        control = CircleControl(diameter: metrics.button)
        super.init(frame: NSRect(x: 0, y: 0, width: metrics.button, height: metrics.button))
        cornerRadius = metrics.button / 2
        if let tone {
            appearance = NSAppearance(named: tone == .light ? .aqua : .darkAqua)
        }
        control.cell?.setAccessibilityElement(false)
        control.refusesFirstResponder = true
        showIcon()
        contentView = control
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { false }

    func enable(canPress: @escaping () -> Bool, onPress: @escaping () -> Void) {
        control.cell?.setAccessibilityElement(true)
        control.refusesFirstResponder = false
        control.canPress = canPress
        control.onPress = onPress
        describe()
    }

    func showConfirmation() {
        setImage(NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil), pointSize: 14)
        confirmation?.invalidate()
        let timer = Timer(timeInterval: Self.confirmationDuration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.showIcon() }
        }
        RunLoop.main.add(timer, forMode: .common)
        confirmation = timer
    }

    func cancelConfirmation() {
        guard confirmation?.isValid == true else { return }
        confirmation?.invalidate()
        showIcon()
    }

    private func describe() {
        guard control.onPress != nil else { return }
        control.cell?.setAccessibilityLabel(action.title)
        control.toolTip = action.toolTip
    }

    private func showIcon() {
        setImage(action.image, pointSize: action.symbolPointSize)
    }

    private func setImage(_ image: NSImage?, pointSize: CGFloat) {
        func sized(_ pointSize: CGFloat) -> NSImage? {
            image?.withSymbolConfiguration(.init(pointSize: pointSize, weight: .medium))
        }
        let size = pointSize * iconScale
        let icon = sized(size)
        let excess = (icon?.size.width ?? 0) / (bounds.width * Self.widestIcon)
        control.image = excess > 1 ? sized(size / excess) : icon
        control.layer?.add(CATransition(), forKey: nil)
    }
}

private final class CircleControl: NSButton {
    private static let iconColor = dynamic(light: gray(28), dark: gray(250))
    private static let fill = dynamic(light: gray(255, alpha: 0.6), dark: gray(28, alpha: 0.66))
    private static let pressedFill = dynamic(light: gray(200, alpha: 0.6), dark: gray(72, alpha: 0.66))

    var canPress: (() -> Bool)?
    var onPress: (() -> Void)?

    init(diameter: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: diameter, height: diameter))
        title = ""
        isBordered = false
        imagePosition = .imageOnly
        (cell as? NSButtonCell)?.highlightsBy = []
        contentTintColor = Self.iconColor
        target = self
        action = #selector(press)
        wantsLayer = true
        layer?.cornerRadius = diameter / 2
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var needsPanelToBecomeKey: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if canPress?() == true { super.mouseDown(with: event) }
    }

    override var isHighlighted: Bool {
        didSet { needsDisplay = true }
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        super.updateLayer()
        layer?.backgroundColor = (isHighlighted ? Self.pressedFill : Self.fill).cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    @objc private func press() {
        onPress?()
    }

    private static func gray(_ value: CGFloat, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: value / 255, green: value / 255, blue: value / 255, alpha: alpha)
    }

    private static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }
}
