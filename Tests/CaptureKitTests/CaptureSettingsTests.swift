import Testing
@testable import CaptureKit

struct CaptureSettingsTests {
    @Test func defaults() {
        let settings = CaptureSettings()
        #expect(settings.corners[.topLeft] == .discard)
        #expect(settings.corners[.topRight] == nil)
        #expect(settings.corners[.bottomLeft] == .save)
        #expect(settings.corners[.bottomRight] == .copy)
        #expect(settings.closesAfterExport)
        #expect(settings.hideDelay == .seconds(15))
        #expect(settings.timeoutAction == .save)
    }

    @Test func assignedSkipsEmptyCorners() {
        var corners = CornerActions()
        #expect(corners.assigned.map(\.corner) == [.topLeft, .bottomLeft, .bottomRight])
        #expect(corners.assigned.map(\.action) == [.discard, .save, .copy])
        corners[.topLeft] = nil
        corners[.topRight] = .copy
        #expect(corners.assigned.map(\.corner) == [.topRight, .bottomLeft, .bottomRight])
        #expect(corners.assigned.map(\.action) == [.copy, .save, .copy])
    }

    @Test(arguments: HideDelay.choices.map(HideDelay.seconds) + [.immediately, .never])
    func hideDelayRoundTrips(delay: HideDelay) {
        #expect(HideDelay(storedValue: delay.storedValue) == delay)
    }

    @Test(arguments: [nil, -2, 1, 7, 61, 100_000])
    func unknownHideDelayFallsBack(value: Int?) {
        #expect(HideDelay(storedValue: value) == .seconds(15))
    }

    @Test func hideDelayStoredValues() {
        #expect(HideDelay.immediately.storedValue == 0)
        #expect(HideDelay.never.storedValue == -1)
        #expect(HideDelay.immediately.interval == nil)
        #expect(HideDelay.never.interval == nil)
        #expect(HideDelay.seconds(120).interval == 120)
    }

    @Test func hideDelayTitles() {
        #expect(HideDelay.choices.map { HideDelay.seconds($0).title } == [
            "5 seconds", "10 seconds", "15 seconds", "20 seconds", "30 seconds", "45 seconds",
            "1 minute", "2 minutes", "5 minutes",
        ])
        #expect(HideDelay.immediately.title == "Immediately")
        #expect(HideDelay.never.title == "Never")
    }

    @Test func menuOrder() {
        var settings = CaptureSettings()
        #expect(settings.actionGroups.map { $0.map(\.title) } == [["Save", "Copy", "Discard"], ["Save and Copy"]])
        settings.customActions = [CustomAction(name: "B"), CustomAction(name: "A"), CustomAction(name: "")]
        #expect(settings.actionGroups.map { $0.map(\.title) } == [["Save", "Copy", "Discard"], ["B", "A", ""]])
        settings.customActions = []
        #expect(settings.actionGroups.map { $0.map(\.title) } == [["Save", "Copy", "Discard"]])
    }

    @Test func customActionsCarryTheirSteps() {
        let seeded = PreviewAction(.saveAndCopy)
        #expect(seeded.exports == [.save, .copy] && !seeded.discards)
        #expect(seeded.symbolName == "square.and.arrow.down.on.square")
        let empty = PreviewAction(CustomAction(name: ""))
        #expect(empty.exports.isEmpty && !empty.discards)
        #expect(PreviewAction(CustomAction(name: "", discards: true)).discards)
    }

    @Test @MainActor func anUnknownSymbolStillGivesAnIcon() {
        for symbolName in ["", "no.such.symbol"] {
            #expect(PreviewAction(CustomAction(name: "", symbolName: symbolName)).image != nil)
        }
    }
}
