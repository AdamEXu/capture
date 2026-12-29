import AppKit
import Testing
@testable import CaptureKit

@MainActor
struct SettingsViewTests {
    private func titles(_ popUp: NSPopUpButton) -> [String] {
        popUp.itemArray.map { $0.isSeparatorItem ? "-" : $0.title }
    }

    @Test func menusFollowTheAgreedOrder() throws {
        let view = GeneralView(settings: CaptureSettings()) { _ in }
        #expect(titles(view.timingCard.delayPopUp) == [
            "Immediately", "-", "5 seconds", "10 seconds", "15 seconds", "20 seconds", "30 seconds", "45 seconds",
            "1 minute", "2 minutes", "5 minutes", "-", "Never",
        ])
        #expect(titles(view.timingCard.actionPopUp) == ["Save", "Copy", "Discard", "-", "Save and Copy"])
        let corners = view.cornerCard.subviews.compactMap { $0 as? ChoicePopUp<ActionID?> }
        #expect(corners.count == 4)
        #expect(corners.allSatisfy { titles($0) == ["Save", "Copy", "Discard", "-", "Save and Copy", "-", "None"] })
    }

    @Test func closedMenusShowIconsWithTheirTitlesInLine() throws {
        var settings = CaptureSettings()
        let long = CustomAction(name: "A name that is much too long for a pop-up")
        let cut = CustomAction(name: "Copy and Discard")
        settings.customActions += [long, cut]
        settings.corners = CornerActions(topLeft: long.actionID, topRight: nil, bottomLeft: .save, bottomRight: cut.actionID)
        let view = GeneralView(settings: settings) { _ in }
        let corners = view.cornerCard.subviews.compactMap { $0 as? ChoicePopUp<ActionID?> }
        let closed = try corners.map { try #require($0.cell as? NSPopUpButtonCell) }
        let shown = Set(closed.compactMap { $0.menuItem?.title.trimmingCharacters(in: .whitespaces) })
        #expect(shown.isSuperset(of: ["None", "Save", "Copy and Discard"]) && shown.contains { $0.hasSuffix("…") })

        let bounds = NSRect(x: 0, y: 0, width: SettingsCard.popUpWidth, height: 24)
        for edges in [closed.map { $0.imageRect(forBounds: bounds).minX }, closed.map { $0.titleRect(forBounds: bounds).minX }] {
            #expect(try #require(edges.max()) - #require(edges.min()) <= 0.5)
        }
        let first = try #require(corners.first { $0.accessibilityLabel() == "Top left corner" })
        #expect(first.accessibilityValue() as? String == long.name && first.toolTip == long.name)
        #expect(corners.filter { $0.toolTip == nil }.count == 3)
        #expect(corners.contains { $0.accessibilityValue() as? String == "None" })
    }

    @Test func menusFollowEditedActions() throws {
        var settings = CaptureSettings()
        settings.corners.topLeft = CustomAction.saveAndCopy.actionID
        settings.timeoutAction = CustomAction.saveAndCopy.actionID
        let view = GeneralView(settings: settings) { _ in }
        let corner = try #require(view.cornerCard.subviews.compactMap { $0 as? ChoicePopUp<ActionID?> }
            .first { $0.accessibilityLabel() == "Top left corner" })
        settings.customActions[0].name = "Both"
        settings.customActions.append(CustomAction(name: "Both"))
        view.show(settings)
        #expect(titles(view.timingCard.actionPopUp) == ["Save", "Copy", "Discard", "-", "Both", "Both"])
        #expect(titles(corner) == ["Save", "Copy", "Discard", "-", "Both", "Both", "-", "None"])
        #expect(corner.indexOfSelectedItem == 4 && view.timingCard.actionPopUp.indexOfSelectedItem == 4)

        settings.customActions = []
        settings.dropMissingActions()
        view.show(settings)
        #expect(titles(corner) == ["Save", "Copy", "Discard", "-", "None"] && corner.titleOfSelectedItem == "None")
        #expect(view.timingCard.actionPopUp.titleOfSelectedItem == "Save")
    }

    @Test func theCloseSwitchShowsAndChangesTheSetting() {
        var settings = CaptureSettings()
        let card = GeneralView(settings: settings) { $0(&settings) }.cornerCard
        #expect(card.closeSwitch.state == .on)
        #expect(card.closeSwitch.accessibilityLabel() == "Close preview after Copy or Save")
        card.closeSwitch.state = .off
        card.closeSwitch.sendAction(card.closeSwitch.action, to: card.closeSwitch.target)
        #expect(!settings.closesAfterExport)
        settings.closesAfterExport = true
        card.show(settings)
        #expect(card.closeSwitch.state == .on)
    }

    @Test func theActionRowFollowsTheDelay() {
        var settings = CaptureSettings()
        let card = GeneralView(settings: settings) { _ in }.timingCard
        #expect(card.delayPopUp.titleOfSelectedItem == "15 seconds" && card.actionPopUp.isEnabled)
        #expect(card.actionLabel.stringValue == "When time runs out")
        settings.hideDelay = .never
        card.show(settings)
        #expect(!card.actionPopUp.isEnabled)
        settings.hideDelay = .immediately
        card.show(settings)
        #expect(card.actionPopUp.isEnabled && card.actionLabel.stringValue == "After capture")
    }
}
