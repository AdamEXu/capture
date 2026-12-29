import AppKit

final class IconPickerViewController: NSViewController {
    static let textInset: CGFloat = 20
    private static let gridHeight: CGFloat = 318
    private static let barHeight: CGFloat = 34
    private static let footerHeight: CGFloat = 32

    struct Section: Equatable {
        let title: String
        let names: [String]
    }

    let searchField = NSSearchField()
    let categoryPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    let resultLabel = NSTextField(labelWithString: "")
    let emptyLabel = NSTextField(labelWithString: "No symbols")
    let nameLabel = NSTextField(labelWithString: "")
    let collectionView = SymbolCollectionView()
    private let layout = SymbolGridLayout()
    let scrollView = NSScrollView()
    private let topSeparator = NSBox()

    private let onChange: (String) -> Void
    private let onDone: () -> Void
    private let library: SymbolLibrary
    private var catalogue: SymbolCatalogue { library.catalogue }
    private var query = ""
    // Placed first for as long as the picker is open when it is not one of the suggestions.
    private let openedWith: String
    private(set) var selectedName: String
    private(set) var sections: [Section] = []
    private(set) var cursor: IndexPath?
    private var showsCursor = false
    private var hovered: IndexPath?

    var isSearching: Bool { !SymbolSearch(query).isEmpty }

    init(
        symbolName: String, library: SymbolLibrary, onChange: @escaping (String) -> Void, onDone: @escaping () -> Void
    ) {
        self.library = library
        self.onChange = onChange
        self.onDone = onDone
        openedWith = symbolName
        selectedName = library.catalogue.canonicalName(symbolName)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        view = NSView()
        configureControls()
        configureGrid()
        layoutViews()
        showBrowsing()
        library.images.onLoad = { [weak self] in self?.showImages() }
        if library.isLoading { library.onLoad = { [weak self] in self?.showLoadedCatalogue() } }
    }

    private func showLoadedCatalogue() {
        selectedName = catalogue.canonicalName(selectedName)
        if isSearching {
            showResults()
        } else {
            let (pointed, origin) = (showsCursor ? cursor.map(name) : nil, scrollView.contentView.bounds.origin)
            showBrowsing()
            if let pointed, let path = path(of: catalogue.canonicalName(pointed)) { moveCursor(to: path) }
            scroll(to: origin.y)
        }
    }

    private func showBrowsing() {
        var categories = catalogue.categories
        let opened = catalogue.canonicalName(openedWith)
        if let suggested = categories.first, !suggested.names.contains(opened), isDrawable(opened) {
            categories[0] = .init(
                title: suggested.title, symbolName: suggested.symbolName, names: [opened] + suggested.names.dropLast()
            )
        }
        categoryPopUp.removeAllItems()
        for category in categories {
            let item = NSMenuItem(title: category.title, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: category.symbolName, accessibilityDescription: nil)
            categoryPopUp.menu?.addItem(item)
        }
        if categories.count > 1 { categoryPopUp.menu?.insertItem(.separator(), at: 1) }
        reload(categories.map { Section(title: $0.title, names: $0.names) })
        showsCursor = false
        cursor = path(of: selectedName)
        scroll(to: 0)
        refreshHighlights()
    }

    private func showResults() {
        let names = SymbolSearch(query).results(in: catalogue, isDrawable: isDrawable)
        reload(names.isEmpty ? [] : [Section(title: "Results", names: names)])
        resultLabel.stringValue = names.count == 1 ? "1 symbol" : "\(names.count.formatted()) symbols"
        showsCursor = true
        cursor = names.isEmpty ? nil : IndexPath(item: 0, section: 0)
        scroll(to: 0)
        refreshHighlights()
        if names.isEmpty { announce(emptyLabel.stringValue) }
    }

    private func reload(_ sections: [Section]) {
        self.sections = sections
        hovered = nil
        layout.grid = SymbolGrid(counts: sections.map(\.names.count))
        collectionView.reloadData()
        categoryPopUp.isHidden = isSearching
        resultLabel.isHidden = !isSearching || sections.isEmpty
        emptyLabel.isHidden = !sections.isEmpty
    }

    private func showImages() {
        for case let item as SymbolItem in collectionView.visibleItems() where item.cell.image == nil {
            item.cell.image = library.images.image(for: item.cell.name)
        }
    }

    private func loadImages() {
        showImages()
        library.images.load { [weak self] in
            guard let self else { return [] }
            let visible = scrollView.contentView.bounds
            let rowBelow = visible.offsetBy(dx: 0, dy: SymbolGrid.cellSize)
            return (layout.grid.paths(in: visible) + layout.grid.paths(in: rowBelow)).map(name)
        }
    }

    private func isDrawable(_ name: String) -> Bool {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    }

    private func path(of name: String) -> IndexPath? {
        for (section, content) in sections.enumerated() {
            if let item = content.names.firstIndex(of: name) { return IndexPath(item: item, section: section) }
        }
        return nil
    }

    private func name(at path: IndexPath) -> String { sections[path.section].names[path.item] }

    func select(_ path: IndexPath) {
        cursor = path
        select(name(at: path))
    }

    private func select(_ name: String) {
        let changed = name != selectedName
        selectedName = name
        refreshHighlights()
        if changed { onChange(name) }
    }

    func commit() {
        if showsCursor, let cursor { select(cursor) }
        onDone()
    }

    func move(_ move: SymbolGrid.Move) {
        guard !sections.isEmpty else { return }
        let visible = scrollView.contentView.bounds
        let shown = layout.grid.paths(in: visible).filter { layout.grid.frame(of: $0).intersects(visible) }
        if let start = shown.first(where: { $0 == cursor }) ?? shown.first(where: { name(at: $0) == selectedName }) {
            moveCursor(to: layout.grid.path(from: start, moving: move))
        } else if let first = shown.first(where: { visible.contains(layout.grid.frame(of: $0)) }) {
            moveCursor(to: first)
        }
    }

    private func moveCursor(to path: IndexPath) {
        guard sections.indices.contains(path.section), sections[path.section].names.indices.contains(path.item) else { return }
        cursor = path
        showsCursor = true
        hovered = nil
        reveal(path)
        refreshHighlights()
        announce(SymbolCell.spokenName(name(at: path)))
    }

    private func announce(_ text: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled, let window = view.window else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private func highlight(at path: IndexPath) -> SymbolCell.Highlight {
        .init(
            isSelected: name(at: path) == selectedName, isHovered: path == hovered,
            isCursor: showsCursor && path == cursor
        )
    }

    private func refreshHighlights() {
        for path in collectionView.indexPathsForVisibleItems() where path.section < sections.count {
            guard path.item < sections[path.section].names.count else { continue }
            (collectionView.item(at: path) as? SymbolItem)?.cell.highlight = highlight(at: path)
        }
        let shown = hovered ?? (showsCursor ? cursor : nil)
        nameLabel.stringValue = shown.map(name) ?? (sections.isEmpty ? "" : selectedName)
    }

    private func hover(at point: NSPoint?) {
        let path = point.flatMap { collectionView.visibleRect.contains($0) ? layout.grid.path(at: $0) : nil }
        guard path != hovered else { return }
        hovered = path
        refreshHighlights()
    }

    private func scroll(to y: CGFloat) {
        collectionView.setFrameSize(NSSize(width: SymbolGrid.width, height: max(layout.grid.height, Self.gridHeight)))
        let limit = max(0, collectionView.frame.height - scrollView.contentView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(max(0, y), limit)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        loadImages()
    }

    private func reveal(_ path: IndexPath) {
        let (frame, visible) = (layout.grid.frame(of: path), scrollView.contentView.bounds)
        if frame.minY < visible.minY {
            scroll(to: frame.minY)
        } else if frame.maxY + SymbolGrid.bottomInset > visible.maxY {
            scroll(to: frame.maxY + SymbolGrid.bottomInset - visible.height)
        }
    }

    @objc private func didScroll() {
        let y = scrollView.contentView.bounds.minY
        topSeparator.isHidden = y < 1
        if !isSearching, !sections.isEmpty {
            let title = sections[layout.grid.section(at: y + 1)].title
            if title != categoryPopUp.titleOfSelectedItem { categoryPopUp.selectItem(withTitle: title) }
        }
        loadImages()
        if hovered != nil, let window = view.window {
            hover(at: collectionView.convert(window.mouseLocationOutsideOfEventStream, from: nil))
        }
    }

    @objc func chooseCategory() {
        guard let section = sections.firstIndex(where: { $0.title == categoryPopUp.titleOfSelectedItem }) else { return }
        scroll(to: layout.grid.top(of: section))
        cursor = nil
        showsCursor = false
        refreshHighlights()
    }

    @objc func searchChanged() {
        guard searchField.stringValue != query else { return }
        query = searchField.stringValue
        if isSearching { showResults() } else { showBrowsing() }
    }
}

extension IconPickerViewController {
    private func configureControls() {
        searchField.placeholderString = "Search symbols"
        searchField.setAccessibilityLabel("Search symbols")
        searchField.controlSize = .large
        searchField.font = .systemFont(ofSize: 13)
        searchField.delegate = self
        searchField.target = self
        searchField.action = #selector(searchChanged)

        categoryPopUp.isBordered = false
        categoryPopUp.font = SymbolSectionHeader.font
        categoryPopUp.target = self
        categoryPopUp.action = #selector(chooseCategory)
        categoryPopUp.setAccessibilityLabel("Category")

        resultLabel.font = SymbolSectionHeader.font
        resultLabel.textColor = .secondaryLabelColor
        emptyLabel.font = .systemFont(ofSize: 15)
        emptyLabel.textColor = .secondaryLabelColor
        nameLabel.font = .systemFont(ofSize: 11)
        nameLabel.textColor = .secondaryLabelColor
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        topSeparator.boxType = .separator
        topSeparator.isHidden = true
    }

    private func configureGrid() {
        collectionView.collectionViewLayout = layout
        collectionView.backgroundColors = [.clear]
        collectionView.register(SymbolItem.self, forItemWithIdentifier: SymbolItem.identifier)
        collectionView.register(
            SymbolSectionHeader.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
            withIdentifier: SymbolSectionHeader.identifier
        )
        collectionView.dataSource = self
        collectionView.setAccessibilityLabel("Symbols")
        collectionView.onHover = { [weak self] in self?.hover(at: $0) }
        collectionView.onClick = { [weak self] point, isDouble in
            guard let self, let path = layout.grid.path(at: point) else { return }
            showsCursor = false
            select(path)
            if isDouble { onDone() }
        }

        scrollView.documentView = collectionView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(didScroll), name: NSView.boundsDidChangeNotification, object: scrollView.contentView
        )
    }

    private func layoutViews() {
        let footerSeparator = NSBox()
        footerSeparator.boxType = .separator
        for subview in [
            searchField, categoryPopUp, resultLabel, scrollView, topSeparator, footerSeparator, nameLabel, emptyLabel,
        ] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        let bar = NSLayoutGuide()
        view.addLayoutGuide(bar)
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: SymbolGrid.width),
            searchField.topAnchor.constraint(equalTo: view.topAnchor, constant: 14),
            searchField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            searchField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            bar.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 4),
            bar.heightAnchor.constraint(equalToConstant: Self.barHeight),
            categoryPopUp.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            categoryPopUp.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            resultLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Self.textInset),
            resultLabel.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            scrollView.topAnchor.constraint(equalTo: bar.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.heightAnchor.constraint(equalToConstant: Self.gridHeight),
            topSeparator.topAnchor.constraint(equalTo: scrollView.topAnchor),
            topSeparator.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topSeparator.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            footerSeparator.topAnchor.constraint(equalTo: scrollView.bottomAnchor),
            footerSeparator.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            footerSeparator.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            nameLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Self.textInset),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -Self.textInset),
            nameLabel.centerYAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.footerHeight / 2),
            view.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: Self.footerHeight),
            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor, constant: -Self.barHeight / 2),
        ])
        scrollView.frame.size = NSSize(width: SymbolGrid.width, height: Self.gridHeight)
        preferredContentSize = view.fittingSize
    }
}

extension IconPickerViewController: NSCollectionViewDataSource {
    func numberOfSections(in collectionView: NSCollectionView) -> Int { sections.count }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].names.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt path: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: SymbolItem.identifier, for: path)
        if let cell = (item as? SymbolItem)?.cell {
            cell.onPress = { [weak self] in self?.select($0) }
            cell.show(name(at: path), image: library.images.image(for: name(at: path)), highlight: highlight(at: path))
        }
        return item
    }

    func collectionView(
        _ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
        at path: IndexPath
    ) -> NSView {
        let header = collectionView.makeSupplementaryView(
            ofKind: kind, withIdentifier: SymbolSectionHeader.identifier, for: path
        )
        (header as? SymbolSectionHeader)?.label.stringValue = sections[path.section].title
        return header
    }
}

extension IconPickerViewController: NSSearchFieldDelegate {
    func controlTextDidChange(_ notification: Notification) { searchChanged() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(moveUp): move(.up)
        case #selector(moveDown): move(.down)
        case #selector(moveLeft): move(.left)
        case #selector(moveRight): move(.right)
        case #selector(insertNewline): commit()
        case #selector(cancelOperation): onDone()
        case #selector(scrollPageUp), #selector(pageUp): scroll(to: scrollView.contentView.bounds.minY - Self.gridHeight)
        case #selector(scrollPageDown), #selector(pageDown): scroll(to: scrollView.contentView.bounds.minY + Self.gridHeight)
        default: return false
        }
        return true
    }
}
