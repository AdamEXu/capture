import AppKit

final class ActionsView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    static let height: CGFloat = 216
    private static let listWidth: CGFloat = 214
    private static let newName = "New Action"

    let list = ActionListCard()
    let editor = ActionEditor()
    let emptyCard = SettingsCard()
    private(set) lazy var picker = IconPicker(symbolName: selected?.symbolName ?? CustomAction.fallbackSymbolName) { [weak self] name in
        self?.edit { $0.symbolName = name }
    }

    private(set) var selectedID: String?
    private var actions: [CustomAction]
    private let update: SettingsUpdate
    private var isShowing = false

    private var table: NSTableView { list.table }
    private var selected: CustomAction? { actions.first { $0.id == selectedID } }

    init(settings: CaptureSettings, update: @escaping SettingsUpdate) {
        actions = settings.customActions
        selectedID = actions.first?.id
        self.update = update
        super.init(frame: .zero)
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
    }

    // The field's editor would otherwise carry its text and undo history over to the next action.
    private func endEditing() {
        if editor.nameField.currentEditor() != nil { window?.makeFirstResponder(table) }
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
        editor.isHidden = selected == nil
        emptyCard.isHidden = selected != nil
        guard let selected else { return }
        editor.show(selected)
        picker.symbolName = selected.symbolName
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
        let buttons = [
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
        for view in [list, editor, emptyCard] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            NSLayoutConstraint.activate([
                view.topAnchor.constraint(equalTo: topAnchor, constant: SettingsView.topInset),
                view.heightAnchor.constraint(equalToConstant: Self.height),
            ])
        }
        for view in [editor, emptyCard] {
            view.leadingAnchor.constraint(equalTo: list.trailingAnchor, constant: SettingsView.spacing).isActive = true
            view.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SettingsView.sideInset).isActive = true
        }
        NSLayoutConstraint.activate([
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
    private static let stepsHeight = ActionsView.height - SettingsView.spacing - SettingsCard.rowHeight * 2

    let nameField = NSTextField()
    let iconButton = NSButton(title: "", target: nil, action: nil)
    let saveBox = NSButton(checkboxWithTitle: "Save", target: nil, action: nil)
    let copyBox = NSButton(checkboxWithTitle: "Copy", target: nil, action: nil)
    let discardBox = NSButton(checkboxWithTitle: "Discard", target: nil, action: nil)

    init() {
        super.init(frame: .zero)
        nameField.usesSingleLineMode = true
        nameField.lineBreakMode = .byTruncatingTail
        nameField.bezelStyle = .roundedBezel
        iconButton.imagePosition = .imageOnly
        iconButton.symbolConfiguration = .init(pointSize: 14, weight: .regular)
        iconButton.imageScaling = .scaleProportionallyDown

        let identity = SettingsCard()
        let row = SettingsCard.rowHeight
        identity.addRow(NSTextField(labelWithString: "Name"), nameField, centerY: row / 2)
        identity.addSeparator(centerY: row)
        identity.addRow(NSTextField(labelWithString: "Icon"), iconButton, centerY: row * 1.5)

        let steps = SettingsCard()
        let boxes = [saveBox, copyBox, discardBox]
        let stepHeight = Self.stepsHeight / CGFloat(boxes.count)
        for (index, box) in boxes.enumerated() {
            if index > 0 { steps.addSeparator(centerY: stepHeight * CGFloat(index)) }
            box.translatesAutoresizingMaskIntoConstraints = false
            steps.addSubview(box)
            NSLayoutConstraint.activate([
                box.leadingAnchor.constraint(equalTo: steps.leadingAnchor, constant: SettingsCard.inset),
                box.centerYAnchor.constraint(equalTo: steps.topAnchor, constant: stepHeight * (CGFloat(index) + 0.5)),
            ])
        }
        for card in [identity, steps] {
            card.translatesAutoresizingMaskIntoConstraints = false
            addSubview(card)
            NSLayoutConstraint.activate([
                card.leadingAnchor.constraint(equalTo: leadingAnchor),
                card.trailingAnchor.constraint(equalTo: trailingAnchor),
            ])
        }
        NSLayoutConstraint.activate([
            identity.topAnchor.constraint(equalTo: topAnchor),
            identity.heightAnchor.constraint(equalToConstant: row * 2),
            steps.bottomAnchor.constraint(equalTo: bottomAnchor),
            steps.heightAnchor.constraint(equalToConstant: Self.stepsHeight),
            nameField.widthAnchor.constraint(equalToConstant: 221),
            iconButton.widthAnchor.constraint(equalToConstant: 48),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ action: CustomAction) {
        // Setting the text again would move the cursor of someone typing.
        if (nameField.currentEditor()?.string ?? nameField.stringValue) != action.name { nameField.stringValue = action.name }
        iconButton.image = PreviewAction(action).image
        iconButton.setAccessibilityValue(action.symbolName)
        saveBox.state = action.saves ? .on : .off
        copyBox.state = action.copies ? .on : .off
        discardBox.state = action.discards ? .on : .off
    }
}
