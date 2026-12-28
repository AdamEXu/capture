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

    @Test func timeoutExports() {
        #expect(TimeoutAction.save.exports == [.save])
        #expect(TimeoutAction.copy.exports == [.copy])
        #expect(TimeoutAction.saveAndCopy.exports == [.save, .copy])
        #expect(TimeoutAction.discard.exports == [])
    }

    @Test func menuOrder() {
        #expect(PreviewAction.allCases.map(\.title) == ["Save", "Copy", "Discard"])
        #expect(TimeoutAction.allCases.map(\.title) == ["Save", "Copy", "Save and Copy", "Discard"])
    }
}
