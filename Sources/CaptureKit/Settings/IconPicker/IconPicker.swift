import AppKit

@MainActor
final class IconPicker: NSObject, NSPopoverDelegate {
    var symbolName: String
    var onChange: (String) -> Void
    var onClose: () -> Void = {}

    private let library = SymbolLibrary.shared
    private var popover: NSPopover?
    private var closingClick: Int?

    var isShown: Bool { popover?.isShown == true }

    init(symbolName: String, onChange: @escaping (String) -> Void) {
        self.symbolName = symbolName
        self.onChange = onChange
    }

    func toggle(relativeTo view: NSView, preferredEdge: NSRectEdge = .maxY) {
        if isShown {
            close()
        } else if closingClick == nil || closingClick != Self.currentClick {
            show(relativeTo: view, preferredEdge: preferredEdge)
        }
    }

    func show(relativeTo view: NSView, preferredEdge: NSRectEdge = .maxY) {
        guard !isShown else { return }
        let content = IconPickerViewController(
            symbolName: symbolName, library: library,
            onChange: { [weak self] name in
                self?.symbolName = name
                self?.onChange(name)
            },
            onDone: { [weak self] in self?.close() }
        )
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = content
        popover.delegate = self
        self.popover = popover
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: preferredEdge)
        content.view.window?.makeFirstResponder(content.searchField)
    }

    func close() {
        popover?.performClose(nil)
    }

    // Pressing the button that opened the picker already closes it, and releasing it would open it again.
    func popoverWillClose(_ notification: Notification) {
        closingClick = Self.currentClick
    }

    func popoverDidClose(_ notification: Notification) {
        popover = nil
        onClose()
    }

    // A press and its release carry the same number.
    private static var currentClick: Int? {
        guard let event = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(event.type) else { return nil }
        return event.eventNumber
    }
}

// Shared by every picker and gone with the last of them.
@MainActor
final class SymbolLibrary {
    private static weak var current: SymbolLibrary?

    static var shared: SymbolLibrary {
        if let current { return current }
        let library = SymbolLibrary()
        current = library
        return library
    }

    let images = SymbolImages()
    private(set) var catalogue = SymbolCatalogue.suggestedOnly
    private(set) var isLoading = true
    var onLoad: () -> Void = {}

    init(directory: URL = SymbolCatalogue.systemDirectory) {
        let suggested = catalogue.categories.flatMap(\.names)
        images.load { suggested }
        Task { [weak self] in
            let catalogue = await Task.detached(priority: .userInitiated) { SymbolCatalogue.load(from: directory) }.value
            guard let self else { return }
            self.catalogue = catalogue
            isLoading = false
            onLoad()
        }
    }
}
