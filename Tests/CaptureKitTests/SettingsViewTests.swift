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
        #expect(titles(view.timingCard.actionPopUp) == ["Save", "Copy", "Save and Copy", "Discard"])
        let corners = view.cornerCard.subviews.compactMap { $0 as? ChoicePopUp<PreviewAction?> }
        #expect(corners.count == 4)
        #expect(corners.allSatisfy { titles($0) == ["Save", "Copy", "Discard", "-", "None"] })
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
