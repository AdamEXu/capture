import Testing
@testable import CaptureKit

struct CaptureDispositionTests {
    private func request(_ exports: ExportSet, _ saving: SavingSettings = SavingSettings()) -> ExportRequest {
        ExportRequest(exports: exports, saving: saving)
    }

    private func disposition(done exports: ExportSet) -> CaptureDisposition {
        var disposition = CaptureDisposition()
        disposition.began(request(exports))
        return disposition
    }

    @Test(arguments: CaptureSettings().actions)
    func timeout(action: PreviewAction) {
        #expect(CaptureDisposition().exportsOnTimeout(action) == action.exports)
        #expect(disposition(done: .save).exportsOnTimeout(action) == [])
        #expect(disposition(done: .copy).exportsOnTimeout(action) == [])
    }

    @Test func aSavedCaptureIsNotSavedAgain() {
        let both = PreviewAction(.saveAndCopy)
        #expect(CaptureDisposition().request(for: both, saving: SavingSettings()).exports == [.save, .copy])
        #expect(disposition(done: .save).request(for: both, saving: SavingSettings()).exports == .copy)
        #expect(disposition(done: .copy).request(for: both, saving: SavingSettings()).exports == [.save, .copy])
    }

    @Test func anotherWayOfSavingWritesItsOwnFile() {
        var small = SavingSettings()
        small.scale = .standard
        var disposition = disposition(done: .save)
        #expect(disposition.request(for: .save, saving: small) == request(.save, small))
        disposition.began(request(.save, small))
        disposition.ended(request(.save, small), failed: .save)
        #expect(disposition.isHandled && disposition.failed == .save)
        #expect(disposition.request(for: .save, saving: small).exports == .save)
        #expect(disposition.request(for: .save, saving: SavingSettings()).exports == [])
        disposition.ended(request(.save, small), failed: [])
        #expect(disposition.failed.isEmpty && disposition.request(for: .save, saving: small).exports == [])
    }

    @Test func replacement() {
        #expect(CaptureDisposition().exportsOnReplacement == [.save])
        #expect(disposition(done: .save).exportsOnReplacement == [])
        #expect(disposition(done: .copy).exportsOnReplacement == [])
    }

    @Test func aCopyDoesNotMakeUpForAFailedSave() {
        var disposition = CaptureDisposition()
        disposition.began(request([.save, .copy]))
        #expect(disposition.isHandled)
        disposition.ended(request([.save, .copy]), failed: .save)
        #expect(!disposition.isHandled && disposition.exportsOnReplacement == .save)
        disposition.ended(request(.copy), failed: [])
        #expect(!disposition.isHandled)
        disposition.began(request(.save))
        #expect(disposition.isHandled)
        disposition.ended(request(.save), failed: [])
        #expect(disposition.isHandled && disposition.failed.isEmpty)
    }
}
