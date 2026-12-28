import AppKit

final class StatusBadge: NSView {
    private let diameter: CGFloat

    var isDone = false {
        didSet {
            guard isDone != oldValue else { return }
            needsDisplay = true
            setAccessibilityValue(isDone ? "Done" : "Not done")
        }
    }

    init(diameter: CGFloat) {
        self.diameter = diameter
        super.init(frame: NSRect(x: 0, y: 0, width: diameter, height: diameter))
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityValue("Not done")
        setContentHuggingPriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { NSSize(width: diameter, height: diameter) }

    override func draw(_ dirtyRect: NSRect) {
        let circle = bounds.insetBy(dx: 0.75, dy: 0.75)
        guard isDone else {
            let ring = NSBezierPath(ovalIn: circle)
            ring.lineWidth = 1.5
            NSColor.tertiaryLabelColor.setStroke()
            ring.stroke()
            return
        }
        NSColor.systemGreen.setFill()
        NSBezierPath(ovalIn: circle).fill()
        let s = circle.width
        let check = NSBezierPath()
        check.move(to: NSPoint(x: circle.minX + s * 0.29, y: circle.minY + s * 0.51))
        check.line(to: NSPoint(x: circle.minX + s * 0.44, y: circle.minY + s * 0.36))
        check.line(to: NSPoint(x: circle.minX + s * 0.71, y: circle.minY + s * 0.65))
        check.lineWidth = max(1.5, s * 0.1)
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        NSColor.white.setStroke()
        check.stroke()
    }
}

@MainActor
enum SetupUI {
    static func label(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        return field
    }

    static func paragraph(_ text: String, width: CGFloat, size: CGFloat = 12, color: NSColor = .secondaryLabelColor) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = .systemFont(ofSize: size)
        field.textColor = color
        field.preferredMaxLayoutWidth = width
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
        return field
    }

    static func button(_ title: String, target: AnyObject, action: Selector, prominence: NSTintProminence = .none) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        button.bezelStyle = .glass
        button.tintProminence = prominence
        return button
    }

    static func stack(_ views: [NSView], axis: NSUserInterfaceLayoutOrientation, spacing: CGFloat, alignment: NSLayoutConstraint.Attribute) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = axis
        stack.spacing = spacing
        stack.alignment = alignment
        return stack
    }

    static func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.isHidden = true
        return box
    }

    static func scrollView(_ content: NSView, insets: NSEdgeInsets) -> NSScrollView {
        let document = FlippedView()
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.verticalScrollElasticity = .none
        scroll.documentView = document
        document.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(content)
        NSLayoutConstraint.activate([
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            content.topAnchor.constraint(equalTo: document.topAnchor, constant: insets.top),
            content.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: insets.left),
            document.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: insets.bottom),
        ])
        return scroll
    }

    static func card(badge: StatusBadge, content: NSView, accessory: NSView? = nil) -> NSView {
        let container = CardView()
        let row = stack([badge, content], axis: .horizontal, spacing: 12, alignment: .top)
        row.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            row.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            container.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: 16),
        ])
        if let accessory {
            accessory.translatesAutoresizingMaskIntoConstraints = false
            accessory.setContentCompressionResistancePriority(.required, for: .horizontal)
            container.addSubview(accessory)
            NSLayoutConstraint.activate([
                accessory.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
                accessory.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                accessory.leadingAnchor.constraint(greaterThanOrEqualTo: row.trailingAnchor, constant: 12),
            ])
        } else {
            container.trailingAnchor.constraint(greaterThanOrEqualTo: row.trailingAnchor, constant: 16).isActive = true
        }
        return container
    }
}

final class CardView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5
        layer.borderColor = NSColor.separatorColor.cgColor
        layer.backgroundColor = NSColor.quinarySystemFill.cgColor
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
