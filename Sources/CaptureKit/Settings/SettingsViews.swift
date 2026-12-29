import AppKit

enum SettingsTab: String, CaseIterable {
    case general, actions, saving

    var title: String {
        switch self {
        case .general: "General"
        case .actions: "Actions"
        case .saving: "Saving"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .actions: "bolt"
        case .saving: "square.and.arrow.down"
        }
    }
}

final class SettingsView: NSView {
    static let width: CGFloat = 732
    static let topInset: CGFloat = 16
    static let sideInset: CGFloat = 24
    static let bottomInset: CGFloat = 24
    static let spacing: CGFloat = 16

    let general: GeneralView
    private(set) lazy var actions = {
        let view = ActionsView(settings: settings, tools: tools, estimator: estimator, update: update) { [weak self] in
            if self?.hasActions == true { self?.onHeight(.actions) }
        }
        hasActions = true
        return view
    }()
    private(set) lazy var saving = {
        let view = SavingView(settings: settings, tools: tools, estimator: estimator, update: update) { [weak self] in
            if self?.hasSaving == true { self?.onHeight(.saving) }
        }
        hasSaving = true
        return view
    }()
    var onHeight: (SettingsTab) -> Void = { _ in }
    private var hasActions = false
    private var hasSaving = false
    private var settings: CaptureSettings
    private let tools: SavingTools
    private let estimator: SizeEstimator
    private let update: SettingsUpdate

    init(settings: CaptureSettings, tools: SavingTools = SavingTools(), update: @escaping SettingsUpdate) {
        self.settings = settings
        self.tools = tools
        self.update = update
        estimator = SizeEstimator(encoder: tools.encoder)
        general = GeneralView(settings: settings, update: update)
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 0))
    }

    required init?(coder: NSCoder) { nil }

    static func generalHeight(compact: Bool) -> CGFloat {
        topInset + GeneralView.height(compact: compact) + bottomInset
    }

    func height(of tab: SettingsTab, compact: Bool) -> CGFloat {
        switch tab {
        case .general: Self.generalHeight(compact: compact)
        case .actions: Self.topInset + actions.height + Self.bottomInset
        case .saving: Self.topInset + saving.height + Self.bottomInset
        }
    }

    func pane(for tab: SettingsTab) -> NSView {
        switch tab {
        case .general: general
        case .actions: actions
        case .saving: saving
        }
    }

    // The pane keeps its place below the tabs while the window changes height around it.
    func show(_ tab: SettingsTab, height: CGFloat) {
        let pane = pane(for: tab)
        if tab == .actions {
            pane.frame = bounds
            pane.autoresizingMask = [.width, .height]
        } else {
            pane.frame = NSRect(x: 0, y: bounds.height - height, width: bounds.width, height: height)
            pane.autoresizingMask = [.width, .minYMargin]
        }
        subviews.filter { $0 !== pane }.forEach { $0.removeFromSuperview() }
        if pane.superview == nil { addSubview(pane) }
    }

    func closeIconPicker() {
        if hasActions { actions.picker.close() }
    }

    func stretchGeneralToWindow() {
        general.frame = bounds
        general.autoresizingMask = [.width, .height]
    }

    func show(_ settings: CaptureSettings) {
        self.settings = settings
        general.show(settings)
        if hasActions { actions.show(settings) }
        if hasSaving { saving.show(settings) }
    }
}

typealias SettingsUpdate = (@escaping (inout CaptureSettings) -> Void) -> Void

final class GeneralView: NSView {
    let cornerCard: CornerCard
    let timingCard: TimingCard

    init(settings: CaptureSettings, update: @escaping SettingsUpdate) {
        cornerCard = CornerCard(
            settings: settings,
            onChange: { corner, action in update { $0.corners[corner] = action } },
            onCloseAfterExport: { closes in update { $0.closesAfterExport = closes } }
        )
        timingCard = TimingCard(
            settings: settings,
            onDelay: { delay in update { $0.hideDelay = delay } },
            onAction: { action in update { $0.timeoutAction = action } }
        )
        super.init(frame: .zero)
        for card in [cornerCard, timingCard] {
            card.translatesAutoresizingMaskIntoConstraints = false
            addSubview(card)
            NSLayoutConstraint.activate([
                card.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsView.sideInset),
                card.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SettingsView.sideInset),
            ])
        }
        // Nothing is pinned to the top: the cards hang from the bottom edge, which stays fixed while the window resizes.
        NSLayoutConstraint.activate([
            timingCard.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -SettingsView.bottomInset),
            cornerCard.bottomAnchor.constraint(equalTo: timingCard.topAnchor, constant: -SettingsView.spacing),
        ])
        show(settings)
    }

    required init?(coder: NSCoder) { nil }

    static func height(compact: Bool) -> CGFloat {
        compact ? TimingCard.height : CornerCard.height + SettingsView.spacing + TimingCard.height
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

    let closeSwitch = NSSwitch()
    private let onCloseAfterExport: (Bool) -> Void
    private var settings: CaptureSettings
    private var popUps: [PreviewCorner: ChoicePopUp<ActionID?>] = [:]
    private var preview: PreviewView?
    private var previewIsDark = false

    init(
        settings: CaptureSettings, onChange: @escaping (PreviewCorner, ActionID?) -> Void,
        onCloseAfterExport: @escaping (Bool) -> Void
    ) {
        self.settings = settings
        self.onCloseAfterExport = onCloseAfterExport
        super.init(frame: .zero)
        heightAnchor.constraint(equalToConstant: Self.height).isActive = true

        let everyCorner = CornerActions(topLeft: .save, topRight: .save, bottomLeft: .save, bottomRight: .save)
        let layout = PreviewLayout.hovered(image: Self.imageSize, corners: everyCorner, metrics: Self.metrics)
        let previewTop = (Self.previewHeight - layout.panelFrame.height) / 2
        for button in layout.buttons {
            let corner = button.corner
            let popUp = ChoicePopUp<ActionID?>(groups: Self.choices(for: settings), onChange: { onChange(corner, $0) })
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
        let actionsChanged = settings.customActions != self.settings.customActions
        self.settings = settings
        if actionsChanged {
            preview?.actions = settings.actions
            popUps.values.forEach { $0.groups = Self.choices(for: settings) }
        }
        preview?.corners = settings.corners
        for (corner, popUp) in popUps { popUp.select(settings.corners[corner]) }
        closeSwitch.state = settings.closesAfterExport ? .on : .off
    }

    private static func choices(for settings: CaptureSettings) -> [[ChoicePopUp<ActionID?>.Choice]] {
        settings.actionGroups.map { $0.map { .init(value: $0.id, title: $0.title, image: $0.menuImage) } } + [[.init(value: nil, title: "None", image: PreviewAction.blankMenuImage)]]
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
            metrics: Self.metrics, settings: settings, mode: .sample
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

    let delayPopUp: ChoicePopUp<HideDelay>
    let actionPopUp: ChoicePopUp<ActionID>
    private var customActions: [CustomAction]
    let actionLabel = NSTextField(labelWithString: "")

    init(settings: CaptureSettings, onDelay: @escaping (HideDelay) -> Void, onAction: @escaping (ActionID) -> Void) {
        customActions = settings.customActions
        delayPopUp = ChoicePopUp(
            groups: [[.immediately], HideDelay.choices.map { .seconds($0) }, [.never]].map { group in
                group.map { .init(value: $0, title: $0.title) }
            },
            onChange: onDelay
        )
        actionPopUp = ChoicePopUp(groups: Self.choices(for: settings), onChange: onAction)
        super.init(frame: .zero)
        heightAnchor.constraint(equalToConstant: Self.height).isActive = true
        addRow(NSTextField(labelWithString: "Hide preview after"), delayPopUp, centerY: Self.rowHeight / 2)
        addSeparator(centerY: Self.rowHeight)
        addRow(actionLabel, actionPopUp, centerY: Self.rowHeight * 1.5)
        for popUp in [delayPopUp, actionPopUp] { popUp.widthAnchor.constraint(equalToConstant: Self.popUpWidth).isActive = true }
    }

    required init?(coder: NSCoder) { nil }

    private static func choices(for settings: CaptureSettings) -> [[ChoicePopUp<ActionID>.Choice]] {
        settings.actionGroups.map { $0.map { .init(value: $0.id, title: $0.title, image: $0.menuImage) } }
    }

    func show(_ settings: CaptureSettings) {
        if settings.customActions != customActions {
            customActions = settings.customActions
            actionPopUp.groups = Self.choices(for: settings)
        }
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
    static let popUpWidth: CGFloat = 164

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

    static func separator() -> NSBox {
        let separator = NSBox()
        separator.boxType = .separator
        return separator
    }

    func addSeparator(centerY: CGFloat) {
        let separator = Self.separator()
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
        var image: NSImage?
    }

    // Replacing the choices clears the selection, so call select afterwards.
    var groups: [[Choice]] {
        didSet { fillMenu() }
    }
    private let onChange: (Value) -> Void
    private let titleWidth: CGFloat = 108

    init(groups: [[Choice]], onChange: @escaping (Value) -> Void) {
        self.groups = groups
        self.onChange = onChange
        super.init(frame: .zero, pullsDown: false)
        translatesAutoresizingMaskIntoConstraints = false
        (cell as? NSPopUpButtonCell)?.usesItemFromMenu = false
        fillMenu()
        target = self
        action = #selector(choose)
    }

    required init?(coder: NSCoder) { nil }

    private var choices: [Choice] { groups.flatMap { $0 } }

    private func fillMenu() {
        removeAllItems()
        var tag = 0
        for group in groups {
            if tag > 0 { menu?.addItem(.separator()) }
            for choice in group {
                let item = NSMenuItem(title: choice.title, action: nil, keyEquivalent: "")
                item.tag = tag
                item.image = choice.image
                menu?.addItem(item)
                tag += 1
            }
        }
    }

    func select(_ value: Value) {
        guard let index = choices.firstIndex(where: { $0.value == value }) else { return }
        selectItem(withTag: index)
        guard let selectedItem else { return }
        let fullTitle = choices[index].title
        let title = shortened(fullTitle)
        let closed = NSMenuItem(title: selectedItem.image == nil ? title : padded(title), action: nil, keyEquivalent: "")
        closed.image = selectedItem.image
        (cell as? NSPopUpButtonCell)?.menuItem = closed
        toolTip = title == fullTitle ? nil : fullTitle
    }

    // An item's own title also holds the mark of a type that is not installed.
    override func accessibilityValue() -> Any? {
        choices.indices.contains(selectedTag()) ? choices[selectedTag()].title : nil
    }

    private func fits(_ title: String) -> Bool {
        (title as NSString).size(withAttributes: [.font: font ?? .systemFont(ofSize: 13)]).width <= titleWidth
    }

    private func shortened(_ title: String) -> String {
        guard !fits(title) else { return title }
        var start = title.prefix(40)
        while !start.isEmpty, !fits(start + "…") { start.removeLast() }
        return start.trimmingCharacters(in: .whitespaces) + "…"
    }

    // AppKit makes room for a long title by moving the icon and the text to the left. With hair spaces filling up the
    // short titles, every pop-up moves them by the same amount and they stay in line.
    private func padded(_ title: String) -> String {
        var title = title
        while fits(title + "\u{200A}") { title += "\u{200A}" }
        return title
    }

    @objc private func choose() {
        onChange(choices[selectedTag()].value)
    }
}
