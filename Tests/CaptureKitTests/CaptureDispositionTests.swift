import Testing
@testable import CaptureKit

struct CaptureDispositionTests {
    @Test(arguments: CaptureSettings().actions)
    func timeout(action: PreviewAction) {
        #expect(CaptureDisposition().exportsOnTimeout(action) == action.exports)
        #expect(CaptureDisposition(done: .save).exportsOnTimeout(action) == [])
        #expect(CaptureDisposition(done: .copy).exportsOnTimeout(action) == [])
    }

    @Test func aSavedCaptureIsNotSavedAgain() {
        let both = PreviewAction(.saveAndCopy)
        #expect(CaptureDisposition().exports(for: both) == [.save, .copy])
        #expect(CaptureDisposition(done: .save).exports(for: both) == .copy)
        #expect(CaptureDisposition(done: .copy).exports(for: both) == [.save, .copy])
    }

    @Test func replacement() {
        #expect(CaptureDisposition().exportsOnReplacement == [.save])
        #expect(CaptureDisposition(done: .save).exportsOnReplacement == [])
        #expect(CaptureDisposition(done: .copy).exportsOnReplacement == [])
    }

    @Test func aCopyDoesNotMakeUpForAFailedSave() {
        var disposition = CaptureDisposition()
        disposition.began([.save, .copy])
        #expect(disposition.isHandled)
        disposition.ended([.save, .copy], failed: .save)
        #expect(!disposition.isHandled && disposition.exportsOnReplacement == .save)
        disposition.ended(.copy, failed: [])
        #expect(!disposition.isHandled)
        disposition.began(.save)
        #expect(disposition.isHandled)
        disposition.ended(.save, failed: [])
        #expect(disposition.isHandled && disposition.failed.isEmpty)
    }
}
