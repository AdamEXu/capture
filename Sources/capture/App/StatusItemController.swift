import AppKit

@MainActor
final class StatusItemController: NSObject {
    private let item: NSStatusItem
    private let onSetup: () -> Void
    private let captureItems: [NSMenuItem]

    init(captureItems: [NSMenuItem], onSetup: @escaping () -> Void) {
        self.captureItems = captureItems
        self.onSetup = onSetup
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        item.button?.image = StatusIcon.make()
        item.button?.setAccessibilityLabel("capture")
        item.menu = makeMenu()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        captureItems.forEach(menu.addItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Setup…", action: #selector(openSetup), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit capture", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc private func openSetup() {
        onSetup()
    }
}
