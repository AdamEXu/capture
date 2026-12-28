import AppKit

final class SettingsView: NSView {
    static let width: CGFloat = 620
    private static let topInset: CGFloat = 16
    private static let sideInset: CGFloat = 24
    private static let bottomInset: CGFloat = 24
    private static let spacing: CGFloat = 16

    let cornerCard: CornerCard
    let timingCard: TimingCard

    init(settings: CaptureSettings, update: @escaping (@escaping (inout CaptureSettings) -> Void) -> Void) {
        cornerCard = CornerCard(
            corners: settings.corners,
            onChange: { corner, action in update { $0.corners[corner] = action } },
            onCloseAfterExport: { closes in update { $0.closesAfterExport = closes } }
        )
        timingCard = TimingCard(
            onDelay: { delay in update { $0.hideDelay = delay } },
            onAction: { action in update { $0.timeoutAction = action } }
        )
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.height(compact: settings.hideDelay == .immediately)))
        for card in [cornerCard, timingCard] {
            card.translatesAutoresizingMaskIntoConstraints = false
            addSubview(card)
            NSLayoutConstraint.activate([
                card.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.sideInset),
                card.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.sideInset),
            ])
        }
        // Nothing is pinned to the top: the cards hang from the bottom edge, which stays fixed while the window resizes.
        NSLayoutConstraint.activate([
            timingCard.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.bottomInset),
            cornerCard.bottomAnchor.constraint(equalTo: timingCard.topAnchor, constant: -Self.spacing),
        ])
        show(settings)
    }

    required init?(coder: NSCoder) { nil }

    static func height(compact: Bool) -> CGFloat {
        let timing = topInset + TimingCard.height + bottomInset
        return compact ? timing : timing + CornerCard.height + spacing
    }

    func show(_ settings: CaptureSettings) {
        cornerCard.show(settings)
        timingCard.show(settings)
    }
}

final class CornerCard: SettingsCard {
    private static let previewHeight: CGFloat = 256
    static let height = previewHeight + rowHeight
    private static let imageSize = CGSize(width: 292, height: 189)
    private static let metrics = PreviewMetrics(scale: 1.35)
    private static let popUpWidth: CGFloat = 100

    let closeSwitch = NSSwitch()
    private let onCloseAfterExport: (Bool) -> Void
    private var corners: CornerActions
    private var popUps: [PreviewCorner: ChoicePopUp<PreviewAction?>] = [:]
    private var preview: PreviewView?
    private var previewIsDark = false

    init(
        corners: CornerActions, onChange: @escaping (PreviewCorner, PreviewAction?) -> Void,
        onCloseAfterExport: @escaping (Bool) -> Void
    ) {
        self.corners = corners
        self.onCloseAfterExport = onCloseAfterExport
        super.init(frame: .zero)
        heightAnchor.constraint(equalToConstant: Self.height).isActive = true

        let everyCorner = CornerActions(topLeft: .save, topRight: .save, bottomLeft: .save, bottomRight: .save)
        let layout = PreviewLayout.hovered(image: Self.imageSize, corners: everyCorner, metrics: Self.metrics)
        let previewTop = (Self.previewHeight - layout.panelFrame.height) / 2
        for button in layout.buttons {
            let corner = button.corner
            let popUp = ChoicePopUp<PreviewAction?>(
                groups: [
                    PreviewAction.allCases.map { .init(value: $0, title: $0.title, symbolName: $0.symbolName) },
                    [.init(value: nil, title: "None")],
                ],
                onChange: { onChange(corner, $0) }
            )
            popUp.showsImageWhenClosed = false
            popUp.setAccessibilityLabel(corner.title)
            popUps[corner] = popUp
            addSubview(popUp)
            NSLayoutConstraint.activate([
                popUp.widthAnchor.constraint(equalToConstant: Self.popUpWidth),
                popUp.centerYAnchor.constraint(equalTo: topAnchor, constant: previewTop + button.frame.midY),
                corner.isLeft
                    ? popUp.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset)
                    : popUp.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset),
            ])
        }
        closeSwitch.target = self
        closeSwitch.action = #selector(toggleClose)
        addSeparator(centerY: Self.previewHeight)
        addRow(NSTextField(labelWithString: "Close preview after Copy or Save"), closeSwitch, centerY: Self.previewHeight + Self.rowHeight / 2)
        updatePreview()
    }

    required init?(coder: NSCoder) { nil }

    func show(_ settings: CaptureSettings) {
        corners = settings.corners
        preview?.corners = corners
        for (corner, popUp) in popUps { popUp.select(corners[corner]) }
        closeSwitch.state = settings.closesAfterExport ? .on : .off
    }

    @objc private func toggleClose() {
        onCloseAfterExport(closeSwitch.state == .on)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updatePreview()
    }

    private func updatePreview() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        guard preview == nil || isDark != previewIsDark else { return }
        preview?.removeFromSuperview()
        let preview = PreviewView(
            image: SamplePreviewImage.make(dark: isDark), imageSize: Self.imageSize,
            metrics: Self.metrics, corners: corners, mode: .sample
        )
        preview.translatesAutoresizingMaskIntoConstraints = false
        addSubview(preview)
        NSLayoutConstraint.activate([
            preview.centerXAnchor.constraint(equalTo: centerXAnchor),
            preview.centerYAnchor.constraint(equalTo: topAnchor, constant: Self.previewHeight / 2),
        ])
        self.preview = preview
        previewIsDark = isDark
    }
}

private extension PreviewCorner {
    var title: String {
        switch self {
        case .topLeft: "Top left corner"
        case .topRight: "Top right corner"
        case .bottomLeft: "Bottom left corner"
        case .bottomRight: "Bottom right corner"
        }
    }
}

final class TimingCard: SettingsCard {
    static let height = rowHeight * 2
    private static let minimumPopUpWidth: CGFloat = 123

    let delayPopUp: ChoicePopUp<HideDelay>
    let actionPopUp: ChoicePopUp<TimeoutAction>
    let actionLabel = NSTextField(labelWithString: "")

    init(onDelay: @escaping (HideDelay) -> Void, onAction: @escaping (TimeoutAction) -> Void) {
        delayPopUp = ChoicePopUp(
            groups: [[.immediately], HideDelay.choices.map { .seconds($0) }, [.never]].map { group in
                group.map { .init(value: $0, title: $0.title) }
            },
            onChange: onDelay
        )
        actionPopUp = ChoicePopUp(
            groups: [TimeoutAction.allCases.map { .init(value: $0, title: $0.title, symbolName: $0.symbolName) }],
            onChange: onAction
        )
        super.init(frame: .zero)
        heightAnchor.constraint(equalToConstant: Self.height).isActive = true
        addRow(NSTextField(labelWithString: "Hide preview after"), delayPopUp, centerY: Self.rowHeight / 2)
        addSeparator(centerY: Self.rowHeight)
        addRow(actionLabel, actionPopUp, centerY: Self.rowHeight * 1.5)
        NSLayoutConstraint.activate([
            delayPopUp.widthAnchor.constraint(equalTo: actionPopUp.widthAnchor),
            delayPopUp.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumPopUpWidth),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ settings: CaptureSettings) {
        delayPopUp.select(settings.hideDelay)
        actionPopUp.select(settings.timeoutAction)
        actionPopUp.isEnabled = settings.hideDelay != .never
        actionLabel.textColor = actionPopUp.isEnabled ? .labelColor : .disabledControlTextColor
        actionLabel.stringValue = settings.hideDelay == .immediately ? "After capture" : "When time runs out"
        actionPopUp.setAccessibilityLabel(actionLabel.stringValue)
    }
}

class SettingsCard: NSView {
    static let inset: CGFloat = 17
    static let rowHeight: CGFloat = 45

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

    func addRow(_ label: NSTextField, _ control: NSControl, centerY: CGFloat) {
        label.font = .systemFont(ofSize: 13)
        control.setAccessibilityLabel(label.stringValue)
        for view in [label, control] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: topAnchor, constant: centerY).isActive = true
        }
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset),
            control.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset),
        ])
    }

    func addSeparator(centerY: CGFloat) {
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(separator)
        NSLayoutConstraint.activate([
            separator.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset),
            separator.centerYAnchor.constraint(equalTo: topAnchor, constant: centerY),
        ])
    }
}

final class ChoicePopUp<Value: Equatable>: NSPopUpButton {
    struct Choice {
        let value: Value
        let title: String
        var symbolName: String?
    }

    // Off: the icons appear only in the open menu.
    var showsImageWhenClosed = true {
        didSet {
            (cell as? NSPopUpButtonCell)?.usesItemFromMenu = showsImageWhenClosed
            updateClosedTitle()
        }
    }

    private let choices: [Choice]
    private let onChange: (Value) -> Void

    init(groups: [[Choice]], onChange: @escaping (Value) -> Void) {
        choices = groups.flatMap { $0 }
        self.onChange = onChange
        super.init(frame: .zero, pullsDown: false)
        translatesAutoresizingMaskIntoConstraints = false
        var tag = 0
        for group in groups {
            if tag > 0 { menu?.addItem(.separator()) }
            for choice in group {
                let item = NSMenuItem(title: choice.title, action: nil, keyEquivalent: "")
                item.tag = tag
                item.image = choice.symbolName.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
                menu?.addItem(item)
                tag += 1
            }
        }
        target = self
        action = #selector(choose)
    }

    required init?(coder: NSCoder) { nil }

    func select(_ value: Value) {
        guard let index = choices.firstIndex(where: { $0.value == value }) else { return }
        selectItem(withTag: index)
        updateClosedTitle()
    }

    private func updateClosedTitle() {
        guard !showsImageWhenClosed else { return }
        (cell as? NSPopUpButtonCell)?.menuItem = NSMenuItem(title: titleOfSelectedItem ?? "", action: nil, keyEquivalent: "")
    }

    @objc private func choose() {
        onChange(choices[selectedTag()].value)
    }
}
