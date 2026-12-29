import AppKit

final class SymbolItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("symbol")

    var cell: SymbolCell { view as! SymbolCell }

    override func loadView() {
        view = SymbolCell(frame: NSRect(x: 0, y: 0, width: SymbolGrid.cellSize, height: SymbolGrid.cellSize))
    }
}

final class SymbolCell: NSView {
    struct Highlight: Equatable {
        var isSelected = false
        var isHovered = false
        var isCursor = false
    }

    private static let inset: CGFloat = 2

    var onPress: ((String) -> Void)?
    var image: NSImage? {
        get { imageView.image }
        set { imageView.image = newValue }
    }
    var highlight = Highlight() {
        didSet { if highlight != oldValue { updateHighlight() } }
    }
    private(set) var name = ""
    private let background = SymbolCellBackground()
    private let imageView = NSImageView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        background.frame = bounds.insetBy(dx: Self.inset, dy: Self.inset)
        background.autoresizingMask = [.width, .height]
        imageView.frame = NSRect(
            origin: NSPoint(x: bounds.midX - SymbolImages.size.width / 2, y: bounds.midY - SymbolImages.size.height / 2),
            size: SymbolImages.size
        )
        imageView.setAccessibilityElement(false)
        addSubview(background)
        addSubview(imageView)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        updateHighlight()
    }

    required init?(coder: NSCoder) { nil }

    func show(_ name: String, image: NSImage?, highlight: Highlight) {
        self.name = name
        self.image = image
        setAccessibilityLabel(Self.spokenName(name))
        self.highlight = highlight
    }

    static func spokenName(_ name: String) -> String {
        name.replacingOccurrences(of: ".", with: " ")
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?(name)
        return true
    }

    override func isAccessibilitySelected() -> Bool { highlight.isSelected }

    private func updateHighlight() {
        background.highlight = highlight
        imageView.contentTintColor = highlight.isSelected ? .alternateSelectedControlTextColor : .labelColor
    }
}

private final class SymbolCellBackground: NSView {
    var highlight = SymbolCell.Highlight() {
        didSet { needsDisplay = true }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        layer.cornerRadius = 9
        layer.cornerCurve = .continuous
        let hover = NSColor.labelColor.withAlphaComponent(0.1)
        let fill = highlight.isSelected ? .controlAccentColor : highlight.isHovered ? hover : .clear
        layer.backgroundColor = fill.cgColor
        layer.borderWidth = highlight.isCursor && !highlight.isSelected ? 2 : 0
        layer.borderColor = NSColor.controlAccentColor.cgColor
    }
}

final class SymbolSectionHeader: NSView, NSCollectionViewElement {
    static let identifier = NSUserInterfaceItemIdentifier("header")
    static let font = NSFont.systemFont(ofSize: 12, weight: .semibold)

    let label = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = Self.font
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: IconPickerViewController.textInset),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
    }

    required init?(coder: NSCoder) { nil }
}

final class SymbolCollectionView: NSCollectionView {
    var onClick: ((NSPoint, _ isDouble: Bool) -> Void)?
    var onHover: ((NSPoint?) -> Void)?

    // The search field keeps the keyboard while symbols are clicked.
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func mouseDown(with event: NSEvent) {
        onClick?(convert(event.locationInWindow, from: nil), event.clickCount == 2)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseMoved(with event: NSEvent) {
        onHover?(convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) { onHover?(nil) }
}
