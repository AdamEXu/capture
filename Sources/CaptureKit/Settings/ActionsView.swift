import AppKit

final class ActionsView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    static let smallestHeight = SettingsCard.rowHeight * 2 + SettingsView.spacing + ActionEditor.stepHeight * 4
    private static let listWidth: CGFloat = 214
    private static let newName = "New Action"

    let list = ActionListCard()
    let scrollView = NSScrollView()
    private(set) var editor: ActionEditor!
    let emptyCard = SettingsCard()
    private(set) lazy var picker = IconPicker(symbolName: selected?.symbolName ?? CustomAction.fallbackSymbolName) { [weak self] name in
        self?.edit { $0.symbolName = name }
    }

    private(set) var selectedID: String?
    private var actions: [CustomAction]
    private let update: SettingsUpdate
    private let onHeight: () -> Void
    private var isShowing = false

    private var table: NSTableView { list.table }
    private var selected: CustomAction? { actions.first { $0.id == selectedID } }

    init(settings: CaptureSettings, tools: SavingTools, estimator: SizeEstimator, update: @escaping SettingsUpdate, onHeight: @escaping () -> Void) {
        actions = settings.customActions
        selectedID = actions.first?.id
        self.update = update
        self.onHeight = onHeight
        super.init(frame: .zero)
        editor = ActionEditor(
            tools: tools, estimator: estimator,
            updateSaving: { [weak self] change in
                self?.edit { action in
                    guard var saving = action.ownSaving else { return }
                    change(&saving)
                    action.ownSaving = saving
                }
            },
            onChooseTool: { tool, path in update { $0.toolPaths[tool] = path } },
            onHeight: { [weak self] in self?.heightDidChange() }
        )
        layoutCards()
        connect()
        table.reloadData()
        showSelection()
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Created before it is needed, since the picker loads its symbols in the background.
        if window != nil { _ = picker }
    }

    func show(_ settings: CaptureSettings) {
        let old = actions
        actions = settings.customActions
        guard actions != old else { return }
        if actions.map(\.id) == old.map(\.id) {
            for (row, action) in actions.enumerated() where action != old[row] {
                (table.view(atColumn: 0, row: row, makeIfNecessary: false) as? ActionCell)?.show(action)
            }
        } else {
            if selected == nil {
                let index = old.firstIndex { $0.id == selectedID } ?? 0
                endEditing()
                selectedID = actions.isEmpty ? nil : actions[min(index, actions.count - 1)].id
            }
            isShowing = true
            table.reloadData()
            isShowing = false
        }
        showSelection()
    }

    func select(_ id: String?) {
        guard id != selectedID, id == nil || actions.contains(where: { $0.id == id }) else { return }
        endEditing()
        selectedID = id
        showSelection()
        editor.scroll(.zero)
    }

    // The field's editor would otherwise carry its text and undo history over to the next action.
    private func endEditing() {
        if let text = window?.firstResponder as? NSTextView, text.isDescendant(of: editor) { window?.makeFirstResponder(table) }
        picker.close()
    }

    private func showSelection() {
        isShowing = true
        defer { isShowing = false }
        if let row = actions.firstIndex(where: { $0.id == selectedID }) {
            if table.selectedRow != row { table.selectRowIndexes([row], byExtendingSelection: false) }
            table.scrollRowToVisible(row)
        }
        list.removeButton.isEnabled = selected != nil
        scrollView.isHidden = selected == nil
        emptyCard.isHidden = selected != nil
        guard let selected else {
            editor.command.reset()
            return onHeight()
        }
        editor.show(selected)
        picker.symbolName = selected.symbolName
    }

    var height: CGFloat { selected == nil ? Self.smallestHeight : max(Self.smallestHeight, editor.height) }

    private func heightDidChange() {
        editor.setFrameSize(NSSize(width: ActionEditor.width + SettingsView.sideInset, height: SettingsView.topInset + editor.height + SettingsView.bottomInset))
        onHeight()
    }

    // The cards only scroll when the screen has no room for all of them.
    func setScrolls(_ scrolls: Bool) {
        scrollView.hasVerticalScroller = scrolls
        scrollView.verticalScrollElasticity = scrolls ? .automatic : .none
    }

    private func edit(_ change: @escaping (inout CustomAction) -> Void) {
        guard let id = selectedID else { return }
        update { settings in
            guard let index = settings.customActions.firstIndex(where: { $0.id == id }) else { return }
            change(&settings.customActions[index])
        }
    }

    @objc private func add() {
        let action = CustomAction(name: Self.newName)
        update { $0.customActions.append(action) }
        select(action.id)
        window?.makeFirstResponder(editor.nameField)
    }

    @objc private func remove() {
        guard let id = selectedID else { return }
        update { $0.customActions.removeAll { $0.id == id } }
        if actions.isEmpty, window?.firstResponder === list.removeButton { window?.makeFirstResponder(list.addButton) }
    }

    @objc private func toggleStep() {
        let (saves, copies, discards) = (editor.saveBox.state == .on, editor.copyBox.state == .on, editor.discardBox.state == .on)
        edit {
            $0.saves = saves
            $0.copies = copies
            $0.discards = discards
        }
    }

    @objc private func toggleCommand() {
        let runs = editor.command.checkbox.state == .on
        edit { $0.runsCommand = runs }
        if runs, editor.command.field.command.isEmpty { window?.makeFirstResponder(editor.command.field) }
    }

    @objc private func toggleDefaults() {
        guard let id = selectedID else { return }
        let uses = editor.defaultsSwitch.state == .on
        update { settings in
            guard let index = settings.customActions.firstIndex(where: { $0.id == id }) else { return }
            settings.customActions[index].useDefaultSaving(uses, defaults: settings.saving)
        }
    }

    @objc private func toggleIconPicker() {
        picker.toggle(relativeTo: editor.iconButton)
    }

    func controlTextDidChange(_ notification: Notification) {
        let name = editor.nameField.currentEditor()?.string ?? editor.nameField.stringValue
        edit { $0.name = name }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { actions.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: ActionCell.identifier, owner: nil) as? ActionCell ?? ActionCell()
        cell.show(actions[row])
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { ActionRowView() }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isShowing, actions.indices.contains(table.selectedRow) else { return }
        select(actions[table.selectedRow].id)
    }

    private func connect() {
        table.dataSource = self
        table.delegate = self
        list.table.onDelete = { [weak self] in self?.remove() }
        editor.nameField.delegate = self
        editor.command.field.onChange = { [weak self] in
            guard let self else { return }
            let command = editor.command.field.command
            edit { $0.command = command }
        }
        let buttons: [(NSControl, Selector)] = [
            (editor.command.checkbox, #selector(toggleCommand)), (editor.defaultsSwitch, #selector(toggleDefaults)),
            (list.addButton, #selector(add)), (list.removeButton, #selector(remove)), (editor.iconButton, #selector(toggleIconPicker)),
            (editor.saveBox, #selector(toggleStep)), (editor.copyBox, #selector(toggleStep)), (editor.discardBox, #selector(toggleStep)),
        ]
        for (button, action) in buttons {
            button.target = self
            button.action = action
        }
    }

    private func layoutCards() {
        let label = NSTextField(labelWithString: "No custom actions")
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        emptyCard.addSubview(label)
        scrollView.documentView = editor
        scrollView.drawsBackground = false
        scrollView.scrollerStyle = .overlay
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.horizontalScrollElasticity = .none
        for view in [list, scrollView, emptyCard] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        for card in [list, emptyCard] {
            card.topAnchor.constraint(equalTo: topAnchor, constant: SettingsView.topInset).isActive = true
            card.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -SettingsView.bottomInset).isActive = true
        }
        for view in [scrollView, emptyCard] {
            view.leadingAnchor.constraint(equalTo: list.trailingAnchor, constant: SettingsView.spacing).isActive = true
        }
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            emptyCard.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SettingsView.sideInset),
            list.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsView.sideInset),
            list.widthAnchor.constraint(equalToConstant: Self.listWidth),
            label.centerXAnchor.constraint(equalTo: emptyCard.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: emptyCard.centerYAnchor),
        ])
    }
}

final class ActionListCard: SettingsCard {
    private static let footerHeight: CGFloat = 28
    private static let rowInset: CGFloat = 6

    let table = ActionTable()
    let addButton = ActionListCard.button("plus", "Add action")
    let removeButton = ActionListCard.button("minus", "Remove action")

    override init(frame: NSRect) {
        super.init(frame: frame)
        let column = NSTableColumn()
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.rowHeight = 28
        table.intercellSpacing = .zero
        table.allowsEmptySelection = false
        table.focusRingType = .none
        table.setAccessibilityLabel("Custom actions")

        let scrollView = NSScrollView()
        scrollView.documentView = table
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: Self.rowInset, left: Self.rowInset, bottom: Self.rowInset, right: Self.rowInset)

        let line = Self.separator()
        let divider = Self.separator()
        for view in [scrollView, line, addButton, divider, removeButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: line.topAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.centerYAnchor.constraint(equalTo: bottomAnchor, constant: -Self.footerHeight),
            addButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            divider.centerXAnchor.constraint(equalTo: leadingAnchor, constant: 36.5),
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.heightAnchor.constraint(equalToConstant: 14),
            divider.centerYAnchor.constraint(equalTo: addButton.centerYAnchor),
            removeButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 38),
        ])
        for button in [addButton, removeButton] {
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 32),
                button.heightAnchor.constraint(equalToConstant: 24),
                button.centerYAnchor.constraint(equalTo: bottomAnchor, constant: -Self.footerHeight / 2),
            ])
        }
    }

    required init?(coder: NSCoder) { nil }

    private static func button(_ symbolName: String, _ label: String) -> NSButton {
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
        let button = NSButton(image: image ?? NSImage(), target: nil, action: nil)
        button.isBordered = false
        button.symbolConfiguration = .init(pointSize: 13, weight: .medium)
        button.contentTintColor = .labelColor
        button.toolTip = label
        button.setAccessibilityLabel(label)
        return button
    }
}

final class ActionTable: NSTableView {
    var onDelete: () -> Void = {}
    private var observers: [NSObjectProtocol] = []

    override func keyDown(with event: NSEvent) {
        if [NSEvent.SpecialKey.delete, .deleteForward].contains(event.specialKey) {
            onDelete()
        } else {
            super.keyDown(with: event)
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = [NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification].compactMap { name in
            newWindow.map {
                NotificationCenter.default.addObserver(forName: name, object: $0, queue: nil) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refreshEmphasis() }
                }
            }
        }
    }

    private func refreshEmphasis() {
        enumerateAvailableRowViews { row, _ in row.isEmphasized = true }
    }
}

// The selection says which action the editor shows, so it stays emphasized while the editor or the icon picker has focus.
private final class ActionRowView: NSTableRowView {
    override var isEmphasized: Bool {
        get { super.isEmphasized }
        set { super.isEmphasized = window?.isMainWindow == true }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        isEmphasized = true
    }

    override func drawSelection(in dirtyRect: NSRect) {
        let color: NSColor = isEmphasized ? .selectedContentBackgroundColor : .unemphasizedSelectedContentBackgroundColor
        color.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
    }
}

private final class ActionCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("action")

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        let icon = NSImageView()
        icon.symbolConfiguration = .init(pointSize: 14, weight: .regular)
        icon.imageScaling = .scaleProportionallyDown
        icon.contentTintColor = .labelColor
        icon.setAccessibilityElement(false)
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingTail
        label.allowsExpansionToolTips = true
        for view in [icon, label] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: leadingAnchor, constant: 17),
            icon.widthAnchor.constraint(equalToConstant: 22),
            icon.heightAnchor.constraint(equalToConstant: 20),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 32),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
        ])
        imageView = icon
        textField = label
    }

    required init?(coder: NSCoder) { nil }

    func show(_ action: CustomAction) {
        imageView?.image = PreviewAction(action).image
        textField?.stringValue = action.name
    }
}

final class ActionEditor: NSView {
    static let width: CGFloat = 454
    static let stepHeight: CGFloat = 37

    let nameField = NSTextField()
    let iconButton = NSButton(title: "", target: nil, action: nil)
    let saveBox = NSButton(checkboxWithTitle: "Save", target: nil, action: nil)
    let copyBox = NSButton(checkboxWithTitle: "Copy", target: nil, action: nil)
    let discardBox = NSButton(checkboxWithTitle: "Discard", target: nil, action: nil)
    let defaultsSwitch = NSSwitch()
    private(set) var command: CommandRow!
    private(set) var saving: SavingControls!
    private let onHeight: () -> Void
    private let identity: StackedCard
    private var steps: StackedCard!
    private var savingCard: StackedCard!
    private var shownID: String?

    init(
        tools: SavingTools, estimator: SizeEstimator, updateSaving: @escaping SavingUpdate,
        onChooseTool: @escaping (ExternalTool, String) -> Void, onHeight: @escaping () -> Void
    ) {
        self.onHeight = onHeight
        nameField.usesSingleLineMode = true
        nameField.lineBreakMode = .byTruncatingTail
        nameField.bezelStyle = .roundedBezel
        iconButton.imagePosition = .imageOnly
        iconButton.symbolConfiguration = .init(pointSize: 14, weight: .regular)
        iconButton.imageScaling = .scaleProportionallyDown
        let nameRow = CardRow("Name"), iconRow = CardRow("Icon")
        nameRow.placeTrailing(nameField, width: 221)
        iconRow.placeTrailing(iconButton, width: 48)
        identity = StackedCard([nameRow, iconRow])
        super.init(frame: .zero)

        command = CommandRow { [weak self] in
            self?.arrange()
            self?.command.scrollToVisible(self?.command.bounds ?? .zero)
        }
        steps = StackedCard([command] + [saveBox, copyBox, discardBox].map { box in
            let row = CardRow(height: Self.stepHeight)
            row.place(box, centerY: Self.stepHeight / 2)
            box.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: SettingsCard.inset).isActive = true
            return row
        })
        saving = SavingControls(
            widths: .init(name: 261, slider: 144, isNarrow: true), tools: tools, estimator: estimator,
            update: updateSaving, onChooseTool: onChooseTool, onLayout: { [weak self] in self?.arrange() }
        )
        let switchRow = CardRow("Use default saving settings")
        switchRow.placeTrailing(defaultsSwitch)
        savingCard = StackedCard([switchRow] + saving.fileRows + saving.imageRows)

        var top = topAnchor
        var gap = SettingsView.topInset
        for card in cards {
            card.translatesAutoresizingMaskIntoConstraints = false
            addSubview(card)
            NSLayoutConstraint.activate([
                card.leadingAnchor.constraint(equalTo: leadingAnchor),
                card.widthAnchor.constraint(equalToConstant: Self.width),
                card.topAnchor.constraint(equalTo: top, constant: gap),
            ])
            (top, gap) = (card.bottomAnchor, SettingsView.spacing)
        }
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    private var cards: [StackedCard] { [identity, steps, savingCard] }

    var height: CGFloat {
        let shown = cards.filter { !$0.isHidden }
        return shown.map(\.height).reduce(0, +) + SettingsView.spacing * CGFloat(shown.count - 1)
    }

    func show(_ action: CustomAction) {
        // Setting the text again would move the cursor of someone typing.
        if (nameField.currentEditor()?.string ?? nameField.stringValue) != action.name { nameField.stringValue = action.name }
        iconButton.image = PreviewAction(action).image
        iconButton.setAccessibilityValue(action.symbolName)
        saveBox.state = action.saves ? .on : .off
        copyBox.state = action.copies ? .on : .off
        discardBox.state = action.discards ? .on : .off
        command.show(action, isNew: action.id != shownID)
        shownID = action.id

        let exports = PreviewAction(action).exports
        defaultsSwitch.state = action.usesDefaultSaving ? .on : .off
        savingCard.isHidden = exports.isEmpty
        saving.show(action.ownSaving ?? SavingSettings(), for: action.usesDefaultSaving ? [] : exports)
        arrange()
    }

    private func arrange() {
        cards.forEach { $0.arrange() }
        onHeight()
    }
}
