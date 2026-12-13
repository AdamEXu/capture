import AppKit

@MainActor
final class StatusItemController: NSObject {
    private let item: NSStatusItem
    private let onSetup: () -> Void

    init(onSetup: @escaping () -> Void) {
        self.onSetup = onSetup
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        item.button?.image = StatusIcon.make()
        item.button?.setAccessibilityLabel("capture")
        item.menu = makeMenu()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Setup…", action: #selector(openSetup), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit capture", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc private func openSetup() {
        onSetup()
    }
}
