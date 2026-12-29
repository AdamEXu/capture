import AppKit

// Never on screen, but without it text fields have no Command-C, Command-V or Command-Z.
@MainActor
enum EditMenu {
    private static var isInstalled = false

    static func install() {
        guard !isInstalled else { return }
        isInstalled = true
        NSApp.mainMenu = make()
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { notification in
                let manager = (notification.object as? UndoManager).map(ObjectIdentifier.init)
                MainActor.assumeIsolated { textChanged(by: manager) }
            }
        }
    }

    static func make() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let menu = NSMenu()
        menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        return menu
    }

    // A text field's delegate does not hear about an undo, so what follows the text as it is typed would miss it.
    private static func textChanged(by manager: ObjectIdentifier?) {
        let editors = NSApp.windows.compactMap { $0.firstResponder as? NSTextView }.filter(\.isFieldEditor)
        editors.first { $0.undoManager.map(ObjectIdentifier.init) == manager }?.didChangeText()
    }
}
