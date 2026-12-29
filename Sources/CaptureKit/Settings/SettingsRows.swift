import AppKit

class CardRow: NSView {
    static let height = SettingsCard.rowHeight
    static let captionedHeight: CGFloat = 53
    private static let captionedLabelY: CGFloat = 20

    let label: NSTextField
    let caption = NSTextField(labelWithString: "")
    var height: CGFloat { didSet { if height != oldValue { invalidateIntrinsicContentSize() } } }
    fileprivate let separator = SettingsCard.separator()
    private var labelY: NSLayoutConstraint!

    init(_ title: String = "", height: CGFloat = CardRow.height) {
        label = NSTextField(labelWithString: title)
        self.height = height
        super.init(frame: .zero)
        clipsToBounds = false
        caption.font = .systemFont(ofSize: 11)
        caption.textColor = .secondaryLabelColor
        caption.lineBreakMode = .byTruncatingTail
        caption.allowsExpansionToolTips = true
        caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        caption.isHidden = true
        for view in [separator, label, caption] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        labelY = label.centerYAnchor.constraint(equalTo: topAnchor, constant: Self.height / 2)
        NSLayoutConstraint.activate([
            separator.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsCard.inset),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SettingsCard.inset),
            separator.centerYAnchor.constraint(equalTo: topAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsCard.inset),
            labelY,
            caption.leadingAnchor.constraint(equalTo: label.leadingAnchor),
            caption.centerYAnchor.constraint(equalTo: topAnchor, constant: 34.5),
        ])
    }

    required init?(coder: NSCoder) { nil }

    var hasCaption: Bool {
        get { !caption.isHidden }
        set {
            caption.isHidden = !newValue
            height = newValue ? Self.captionedHeight : Self.height
            labelY.constant = newValue ? Self.captionedLabelY : Self.height / 2
        }
    }

    func place(_ view: NSView, centerY: CGFloat = CardRow.height / 2) {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        view.centerYAnchor.constraint(equalTo: topAnchor, constant: centerY).isActive = true
    }

    func placeTrailing(_ control: NSView, width: CGFloat? = nil) {
        place(control)
        control.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SettingsCard.inset).isActive = true
        if let width { control.widthAnchor.constraint(equalToConstant: width).isActive = true }
        if control is NSControl { control.setAccessibilityLabel(label.stringValue) }
    }
}

final class StackedCard: SettingsCard {
    let rows: [CardRow]

    init(_ rows: [CardRow]) {
        self.rows = rows
        super.init(frame: .zero)
        rows.forEach(addSubview)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    var height: CGFloat { rows.filter { !$0.isHidden }.map(\.height).reduce(0, +) }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: height) }

    func arrange() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        var y: CGFloat = 0
        for row in rows where !row.isHidden {
            row.frame = NSRect(x: 0, y: y, width: bounds.width, height: row.height)
            row.separator.isHidden = y == 0
            y += row.height
        }
        super.layout()
    }
}
