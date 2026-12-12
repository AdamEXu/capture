import AppKit

@MainActor
final class StatusItemController {
    private let item: NSStatusItem

    init() {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = StatusIcon.make()
        item.button?.setAccessibilityLabel("capture")
        item.menu = makeMenu()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit capture", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }
}
