import AppKit

@MainActor
final class StatusItemController: NSObject {
    private let item: NSStatusItem
    private let onSettings: () -> Void
    private let onSetup: () -> Void

    init(captureItems: [NSMenuItem], onSettings: @escaping () -> Void, onSetup: @escaping () -> Void) {
        self.onSettings = onSettings
        self.onSetup = onSetup
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        item.button?.image = StatusIcon.make()
        item.button?.setAccessibilityLabel("capture")
        item.menu = Self.makeMenu(captureItems: captureItems, target: self)
    }

    static func makeMenu(captureItems: [NSMenuItem], target: AnyObject?) -> NSMenu {
        let menu = NSMenu()
        captureItems.forEach(menu.addItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = target
        menu.addItem(withTitle: "Setup…", action: #selector(openSetup), keyEquivalent: "").target = target
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit capture", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc private func openSettings() {
        onSettings()
    }

    @objc private func openSetup() {
        onSetup()
    }
}
