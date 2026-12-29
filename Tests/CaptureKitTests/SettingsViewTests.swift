import AppKit
import Testing
@testable import CaptureKit

@MainActor
struct SettingsViewTests {
    private func titles(_ popUp: NSPopUpButton) -> [String] {
        popUp.itemArray.map { $0.isSeparatorItem ? "-" : $0.title }
    }

    @Test func menusFollowTheAgreedOrder() throws {
        let view = SettingsView(settings: CaptureSettings()) { _ in }
        #expect(titles(view.timingCard.delayPopUp) == [
            "Immediately", "-", "5 seconds", "10 seconds", "15 seconds", "20 seconds", "30 seconds", "45 seconds",
            "1 minute", "2 minutes", "5 minutes", "-", "Never",
        ])
        #expect(titles(view.timingCard.actionPopUp) == ["Save", "Copy", "Discard", "-", "Save and Copy"])
        let corners = view.cornerCard.subviews.compactMap { $0 as? ChoicePopUp<ActionID?> }
        #expect(corners.count == 4)
        #expect(corners.allSatisfy { titles($0) == ["Save", "Copy", "Discard", "-", "Save and Copy", "-", "None"] })
    }

    @Test func menusFollowEditedActions() throws {
        var settings = CaptureSettings()
        settings.corners.topLeft = CustomAction.saveAndCopy.actionID
        settings.timeoutAction = CustomAction.saveAndCopy.actionID
        let view = SettingsView(settings: settings) { _ in }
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
        let card = SettingsView(settings: settings) { $0(&settings) }.cornerCard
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
        let card = SettingsView(settings: settings) { _ in }.timingCard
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
