import AppKit
import Testing
@testable import CaptureKit

@MainActor
final class ActionsViewTests {
    private let suite = NSTemporaryDirectory() + "capture.tests.\(UUID().uuidString)"
    private let store: SettingsStore
    private let controller: SettingsWindowController
    private let window: NSWindow
    private let content: SettingsView
    private let view: ActionsView

    init() throws {
        store = SettingsStore(defaults: try #require(UserDefaults(suiteName: suite)))
        controller = SettingsWindowController(store: store)
        window = controller.makeWindow()
        controller.select(.actions)
        content = try #require(window.contentView as? SettingsView)
        view = content.actions
    }

    deinit {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(atPath: suite + ".plist")
    }

    private var names: [String] { store.settings.customActions.map(\.name) }

    private func fill(_ names: String...) {
        store.update { $0.customActions = names.map { CustomAction(id: $0, name: $0) } }
        view.select(names[0])
    }

    private func type(_ text: String) throws {
        let editor = try #require(view.editor.nameField.currentEditor() as? NSTextView)
        editor.insertText(text, replacementRange: editor.selectedRange())
    }

    @Test func showsTheSelectedAction() {
        defer { window.close() }
        #expect(view.selectedID == "saveAndCopy" && view.list.table.selectedRow == 0)
        #expect(view.editor.nameField.stringValue == "Save and Copy")
        #expect(view.editor.saveBox.state == .on && view.editor.copyBox.state == .on && view.editor.discardBox.state == .off)
        #expect(view.editor.iconButton.accessibilityLabel() == "Icon" && view.editor.nameField.accessibilityLabel() == "Name")
    }

    @Test func addingSelectsTheNewActionReadyToBeNamed() throws {
        defer { window.close() }
        view.list.addButton.performClick(nil)
        #expect(names == ["Save and Copy", "New Action"])
        #expect(view.list.table.selectedRow == 1)
        #expect(view.editor.nameField.currentEditor()?.selectedRange == NSRange(location: 0, length: 10))
        try type("Ship")
        try type(" it")
        #expect(names == ["Save and Copy", "Ship it"])
        #expect(content.general.timingCard.actionPopUp.itemTitles.last == "Ship it")
        let cell = view.list.table.view(atColumn: 0, row: 1, makeIfNecessary: true) as? NSTableCellView
        #expect(cell?.textField?.stringValue == "Ship it")
    }

    @Test func undoingANameChangesTheAction() throws {
        defer { window.close() }
        EditMenu.install()
        window.makeFirstResponder(view.editor.nameField)
        try type("Both")
        #expect(names == ["Both"])
        view.editor.nameField.currentEditor()?.undoManager?.undo()
        #expect(names == ["Save and Copy"])
    }

    @Test func removingSelectsTheNeighbour() {
        defer { window.close() }
        fill("a", "b", "c")
        view.select("b")
        window.makeFirstResponder(view.editor.nameField)
        view.list.removeButton.performClick(nil)
        #expect(names == ["a", "c"] && view.selectedID == "c" && view.editor.nameField.stringValue == "c")
        #expect(view.editor.nameField.currentEditor() == nil)
        view.list.table.onDelete()
        #expect(names == ["a"] && view.selectedID == "a")
    }

    @Test func theLastRemovalLeavesTheEmptyState() {
        defer { window.close() }
        view.list.removeButton.performClick(nil)
        #expect(names.isEmpty && view.selectedID == nil)
        #expect(!view.emptyCard.isHidden && view.scrollView.isHidden && !view.list.removeButton.isEnabled)
        view.list.addButton.performClick(nil)
        #expect(view.emptyCard.isHidden && !view.scrollView.isHidden && view.list.removeButton.isEnabled)
    }

    @Test func editsReachOnlyTheSelectedAction() {
        defer { window.close() }
        fill("a", "b")
        view.list.table.selectRowIndexes([1], byExtendingSelection: false)
        view.editor.discardBox.performClick(nil)
        view.picker.onChange("scissors")
        let actions = store.settings.customActions
        #expect(actions[0] == CustomAction(id: "a", name: "a"))
        #expect(actions[1] == CustomAction(id: "b", name: "b", symbolName: "scissors", discards: true))
        #expect(view.picker.symbolName == "scissors")
    }

    @Test func reopeningReturnsToTheSameTabAndAction() throws {
        fill("a", "b", "c")
        view.select("b")
        window.close()
        let reopened = controller.makeWindow()
        defer { reopened.close() }
        #expect(controller.tab == .actions)
        #expect((reopened.contentView as? SettingsView)?.actions.selectedID == "b")
    }
}
