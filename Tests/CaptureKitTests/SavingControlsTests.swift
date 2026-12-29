import AppKit
import Testing
@testable import CaptureKit

@MainActor
final class SavingControlsTests {
    private let suite = NSTemporaryDirectory() + "capture.tests.\(UUID().uuidString)"
    private let store: SettingsStore
    private let fixture: ToolFixture
    private let controller: SettingsWindowController
    private let window: NSWindow
    private let content: SettingsView

    init() throws {
        store = SettingsStore(defaults: try #require(UserDefaults(suiteName: suite)))
        fixture = try ToolFixture()
        let prefixes = [fixture.path("brew")]
        let locator = ToolLocator(prefixes: prefixes, shell: try fixture.shell())
        let installers = Dictionary(uniqueKeysWithValues: ExternalTool.allCases.map {
            ($0, ToolInstaller(tool: $0, locator: locator, prefixes: prefixes))
        })
        let tools = SavingTools(installer: { installers[$0]! }, encoder: ImageEncoder(locator: locator))
        controller = SettingsWindowController(store: store, tools: tools)
        window = controller.makeWindow()
        content = try #require(window.contentView as? SettingsView)
    }

    deinit {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(atPath: suite + ".plist")
    }

    private var controls: SavingControls { content.saving.controls }
    private var field: NameField { controls.nameField }
    private var name: String { store.settings.saving.name.text }

    private func edit() {
        controller.select(.saving)
        window.makeFirstResponder(field)
        field.editor.setSelectedRange(NSRange(location: field.editor.attributedString().length, length: 0))
    }

    @Test func tokensBehaveLikeSingleCharacters() {
        defer { window.close() }
        edit()
        #expect(field.editor.attributedString().length == "Capture # at #".count)
        field.editor.deleteBackward(nil)
        #expect(name == "Capture {date} at ")
        field.insert(.app)
        field.editor.insertText("!", replacementRange: field.editor.selectedRange())
        #expect(name == "Capture {date} at {app}!")
        field.editor.moveLeft(nil)
        field.editor.moveLeft(nil)
        field.editor.insertText("/", replacementRange: field.editor.selectedRange())
        #expect(name == "Capture {date} at /{app}!")
        #expect(field.accessibilityValue() == "Capture Date at / App !")
    }

    @Test func aTypedTokenBecomesAPill() {
        defer { window.close() }
        edit()
        for character in "{size}" { field.editor.insertText(String(character), replacementRange: field.editor.selectedRange()) }
        #expect(name == "Capture {date} at {time}{size}")
        #expect(field.editor.attributedString().length == "Capture # at ##".count)
    }

    @Test func tokensSurviveCopyPasteAndUndo() {
        defer { window.close() }
        EditMenu.install()
        edit()
        let pasteboard = NSPasteboard(name: .init("capture.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        field.editor.selectAll(nil)
        pasteboard.declareTypes([.string], owner: nil)
        #expect(field.editor.writeSelection(to: pasteboard, type: .string))
        #expect(pasteboard.string(forType: .string) == "Capture {date} at {time}")
        field.editor.deleteBackward(nil)
        #expect(name == "")
        field.editor.undoManager?.undo()
        #expect(name == "Capture {date} at {time}")
        field.editor.undoManager?.redo()
        #expect(name == "")
        #expect(field.editor.readSelection(from: pasteboard, type: .string))
        #expect(name == "Capture {date} at {time}")
        #expect(field.editor.attributedString().length == "Capture # at #".count)
    }

    @Test func choosingATypeWithoutItsToolOffersToInstallIt() async throws {
        defer { window.close() }
        try fixture.script("brew/bin/brew", "sleep 5")
        controller.select(.saving)
        let small = content.saving.height
        controls.typePopUp.selectItem(withTitle: "WebP")
        controls.typePopUp.sendAction(controls.typePopUp.action, to: controls.typePopUp.target)
        #expect(await eventually { !self.controls.toolRow.isHidden })
        #expect(controls.toolRow.label.stringValue == "WebP needs a free tool, cwebp" && controls.toolRow.mainButton.title == "Install")
        #expect(controls.typePopUp.accessibilityValue() as? String == "WebP")
        #expect((controls.typePopUp.cell as? NSPopUpButtonCell)?.menuItem?.title == "WebP")
        #expect(store.settings.saving.type == .webp && store.settings.saving.fallbackType == .png)
        #expect(content.saving.height == small + CardRow.captionedHeight + CardRow.height)
        controls.toolRow.mainButton.performClick(nil)
        #expect(controls.toolRow.mainButton.title == "Cancel")
        controls.toolRow.mainButton.performClick(nil)
        #expect(controls.toolRow.mainButton.title == "Install")
    }

    @Test func aChosenCopyIsUsedAndRemembered() async throws {
        defer { window.close() }
        store.update { $0.saving.choose(.webp) }
        controller.select(.saving)
        #expect(await eventually { self.controls.toolRow.mainButton.title == "Get Homebrew" })
        #expect(!controls.toolRow.secondaryButton.isHidden)
        controls.use(try fixture.script("mine", "exit 1"), for: .cwebp)
        #expect(await eventually { self.controls.toolRow.caption.stringValue == "The copy you chose doesn’t work" })
        let working = try fixture.script("cwebp", ToolFixture.workingWebP)
        controls.use(working, for: .cwebp)
        #expect(await eventually { self.controls.toolRow.isHidden })
        #expect(store.settings.toolPaths[.cwebp] == working)
    }

    @Test func anActionKeepsItsOwnSavingSettings() {
        defer { window.close() }
        controller.select(.actions)
        let editor = content.actions.editor!
        let simple = editor.height
        editor.defaultsSwitch.state = .off
        editor.defaultsSwitch.sendAction(editor.defaultsSwitch.action, to: editor.defaultsSwitch.target)
        #expect(editor.height > simple)
        editor.saving.scalePopUp.selectItem(at: 1)
        editor.saving.scalePopUp.sendAction(editor.saving.scalePopUp.action, to: editor.saving.scalePopUp.target)
        #expect(store.settings.customActions[0].ownSaving?.scale == .standard && store.settings.saving.scale == .retina)
        editor.saveBox.performClick(nil)
        #expect(editor.height == simple + CardRow.height)
        editor.copyBox.performClick(nil)
        #expect(editor.height == ActionsView.smallestHeight)
    }

    @Test func testingACommandShowsItsImageOrItsError() async throws {
        defer { window.close() }
        controller.select(.actions)
        let command = content.actions.editor.command!
        command.checkbox.performClick(nil)
        #expect(!command.testButton.isEnabled && window.firstResponder === command.field.editor)
        command.field.editor.insertText("cp {input} {output}", replacementRange: command.field.editor.selectedRange())
        #expect(store.settings.customActions[0].activeCommand == "cp {input} {output}")
        #expect(!command.field.editor.isAutomaticQuoteSubstitutionEnabled && !command.field.editor.isAutomaticDashSubstitutionEnabled)
        command.testButton.performClick(nil)
        #expect(await eventually { !command.resultImage.isHidden })
        store.update { $0.customActions[0].command = "echo nope >&2; exit 1" }
        command.testButton.performClick(nil)
        #expect(await eventually { !command.errorBox.isHidden })
        #expect(command.errorBox.text.stringValue == "nope" && command.resultImage.isHidden)
    }

    @Test func aShortScreenScrollsOnlyTheEditor() {
        defer { window.close() }
        controller.visibleFrame = { _ in NSRect(x: 0, y: 0, width: 1512, height: 500) }
        controller.select(.actions)
        #expect(!content.actions.scrollView.hasVerticalScroller)
        let editor = content.actions.editor!
        editor.defaultsSwitch.performClick(nil)
        #expect(window.frame.height == 500 && content.actions.scrollView.hasVerticalScroller)
        editor.defaultsSwitch.performClick(nil)
        #expect(window.frame.height < 500 && !content.actions.scrollView.hasVerticalScroller)
    }

    @Test func reopeningTheTabLeavesTheNameUnfocused() {
        controller.select(.saving)
        window.close()
        let reopened = controller.makeWindow()
        defer { reopened.close() }
        reopened.alphaValue = 0
        reopened.orderBack(nil)
        #expect(controller.tab == .saving && !(reopened.firstResponder is NSTextView))
    }

    @Test func leavingAFieldForgetsItsUndo() throws {
        defer { window.close() }
        EditMenu.install()
        store.update { settings in
            settings.customActions = ["a", "b"].map { id in
                var action = CustomAction(id: id, name: id)
                action.runsCommand = true
                action.command = "\(id) {input} {output}"
                action.useDefaultSaving(false, defaults: settings.saving)
                return action
            }
        }
        controller.select(.actions)
        let actions = content.actions, editor = actions.editor!
        for field in [editor.command.field, editor.saving.nameField] as [EditedField] {
            actions.select("a")
            window.makeFirstResponder(field)
            field.editor.insertText("some longer text", replacementRange: field.editor.selectedRange())
            #expect(field.editor.undoManager?.canUndo == true)
            actions.select("b")
            let old = store.settings.customActions[1]
            window.makeFirstResponder(field)
            #expect(field.editor.undoManager?.canUndo == false)
            field.editor.undoManager?.undo()
            #expect(store.settings.customActions[1] == old)
            window.makeFirstResponder(nil)
            #expect(window.undoManager?.canUndo == false)
        }
    }

    @Test func aToolInstalledByHandIsNoticedAfterAFailure() async throws {
        defer { window.close() }
        try fixture.script("brew/bin/brew", "echo 'Error: No internet' >&2; exit 1")
        controller.select(.saving)
        store.update { $0.saving.choose(.webp) }
        #expect(await eventually { self.controls.toolRow.mainButton.title == "Install" })
        controls.toolRow.mainButton.performClick(nil)
        #expect(await eventually { self.controls.toolRow.mainButton.title == "Try Again" })
        try fixture.script("brew/bin/cwebp", ToolFixture.workingWebP)
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        #expect(await eventually { self.controls.toolRow.isHidden })
    }

    private func showCommand(_ text: String) -> CommandRow {
        store.update {
            $0.customActions[0].runsCommand = true
            $0.customActions[0].command = text
        }
        controller.select(.actions)
        return content.actions.editor.command
    }

    @Test func aSecondClickOnTestDoesNotCancelIt() async {
        defer { window.close() }
        let command = showCommand("sleep 2; cp {input} {output}")
        command.testButton.performClick(nil)
        command.testButton.performClick(nil)
        #expect(await eventually { command.testButton.title == "Cancel" })
        #expect(await eventually { command.outcome != nil })
        command.testButton.performClick(nil)
        #expect(await eventually { command.testButton.title == "Cancel" })
        command.testButton.performClick(nil)
        #expect(command.testButton.title == "Test")
    }

    @Test func closingTheWindowStopsATest() async {
        let command = showCommand("echo $$ > '\(fixture.path("pid"))'; sleep 60; true")
        command.testButton.performClick(nil)
        #expect(await eventually { !self.fixture.text("pid").isEmpty })
        window.close()
        #expect(await eventually { !isRunning(self.fixture.text("pid")) })
    }

    @Test(arguments: [
        ("magick {input} \\\n  -resize 50% \\\r\n  {output}\n", "magick {input} -resize 50% {output}"),
        ("# Shrink\ncd /tmp\n\nif true; then\n  cat {input} |\n  cat > {output}\nfi", "cd /tmp; if true; then cat {input} | cat > {output}; fi"),
        (" a  b ", " a  b "),
    ])
    func aPastedCommandBecomesOneLine(text: String, expected: String) {
        defer { window.close() }
        let field = showCommand("").field
        window.makeFirstResponder(field)
        let pasteboard = NSPasteboard(name: .init("capture.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString(text, forType: .string)
        #expect(field.editor.readSelection(from: pasteboard))
        #expect(store.settings.customActions[0].command == expected)
    }
}
