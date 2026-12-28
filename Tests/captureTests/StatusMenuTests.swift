import AppKit
import Testing
@testable import capture

@MainActor
struct StatusMenuTests {
    private func item(_ title: String) -> NSMenuItem {
        NSMenuItem(title: title, action: nil, keyEquivalent: "")
    }

    private func titles(_ menu: NSMenu) -> [String] {
        menu.items.map { $0.isSeparatorItem ? "-" : $0.title }
    }

    @Test func listsSettingsAboveSetup() {
        let menu = StatusItemController.makeMenu(captureItems: [item("Capture Region"), item("Capture Screen")], target: nil)
        #expect(titles(menu) == ["Capture Region", "Capture Screen", "-", "Settings…", "Setup…", "-", "Quit capture"])
    }

    @Test func keepsTheShortcutConflictNoteWithTheCaptureItems() {
        let captureItems = [item("Capture Region"), item("Capture Screen"), item("Some shortcuts are in use by another app")]
        let menu = StatusItemController.makeMenu(captureItems: captureItems, target: nil)
        #expect(titles(menu).prefix(5) == ["Capture Region", "Capture Screen", "Some shortcuts are in use by another app", "-", "Settings…"])
    }

    @Test func settingsUsesCommandComma() throws {
        let menu = StatusItemController.makeMenu(captureItems: [], target: nil)
        let settings = try #require(menu.item(withTitle: "Settings…"))
        #expect(settings.keyEquivalent == ",")
        #expect(settings.keyEquivalentModifierMask == .command)
    }
}
