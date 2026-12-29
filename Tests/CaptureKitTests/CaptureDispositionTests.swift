import Testing
@testable import CaptureKit

struct CaptureDispositionTests {
    private static let failedSave = ExportFailure(save: "Disk full")

    private func request(_ exports: ExportSet, _ saving: SavingSettings = SavingSettings(), command: String? = nil) -> ExportRequest {
        ExportRequest(exports: exports, saving: saving, command: command)
    }

    private func disposition(done exports: ExportSet) -> CaptureDisposition {
        var disposition = CaptureDisposition()
        disposition.began(request(exports))
        return disposition
    }

    @Test(arguments: CaptureSettings().actions)
    func timeout(action: PreviewAction) {
        let request = CaptureSettings().request(for: action)
        #expect(CaptureDisposition().requestOnTimeout(request) == (action.exports.isEmpty ? nil : request))
        #expect(disposition(done: .save).requestOnTimeout(request) == nil)
        #expect(disposition(done: .copy).requestOnTimeout(request) == nil)
    }

    @Test func aSavedCaptureIsNotSavedAgain() {
        let both = request([.save, .copy])
        #expect(CaptureDisposition().remaining(of: both) == both)
        #expect(disposition(done: .save).remaining(of: both).exports == .copy)
        #expect(disposition(done: .copy).remaining(of: both) == both)
    }

    @Test func anotherWayOfSavingWritesItsOwnFile() {
        var small = SavingSettings()
        small.scale = .standard
        var disposition = disposition(done: .save)
        #expect(disposition.remaining(of: request(.save, small)) == request(.save, small))
        disposition.began(request(.save, small))
        disposition.ended(request(.save, small), Self.failedSave)
        #expect(disposition.isHandled && disposition.failed == .save)
        #expect(disposition.remaining(of: request(.save, small)).exports == .save)
        #expect(disposition.remaining(of: request(.save)).isEmpty)
        disposition.ended(request(.save, small), nil)
        #expect(disposition.failed.isEmpty && disposition.remaining(of: request(.save, small)).isEmpty)
    }

    @Test func aCommandMakesItsOwnFileOnce() {
        let bordered = request([.save, .copy], command: "border")
        var disposition = disposition(done: .save)
        #expect(disposition.remaining(of: bordered) == bordered)
        disposition.began(bordered)
        disposition.ended(bordered, ExportFailure(copy: "Refused"))
        #expect(disposition.remaining(of: bordered) == request(.copy, command: "border"))
        #expect(disposition.remaining(of: request(.save, command: "border")).isEmpty)
    }

    @Test func aCommandAloneDoesNotKeepTheScreenshotSafe() {
        let upload = request([], command: "upload")
        var disposition = CaptureDisposition()
        #expect(disposition.requestOnTimeout(upload) == upload)
        disposition.began(upload)
        #expect(!disposition.isHandled && disposition.requestOnTimeout(upload) == nil)
        #expect(disposition.requestOnTimeout(request(.save)) == request(.save))
        #expect(disposition.remaining(of: upload) == upload)
        disposition.ended(upload, ExportFailure(command: "Offline"))
        #expect(disposition.hasFailed && disposition.requestOnTimeout(upload) == upload)
        disposition.ended(request(.copy), nil)
        #expect(!disposition.hasFailed)
    }

    @Test func replacement() {
        #expect(CaptureDisposition().requestOnReplacement(CaptureSettings()) == request(.save))
        #expect(disposition(done: .save).requestOnReplacement(CaptureSettings()) == nil)
        #expect(disposition(done: .copy).requestOnReplacement(CaptureSettings()) == nil)
    }

    @Test func replacementRepeatsAFailedSaveTheSameWay() {
        var settings = CaptureSettings(), own = SavingSettings()
        own.scale = .standard
        settings.customActions[0].useDefaultSaving(false, defaults: own)
        settings.customActions[0].runsCommand = true
        settings.customActions[0].command = "border"
        let failed = settings.request(for: PreviewAction(settings.customActions[0]))
        #expect(failed.command == "border" && failed.saving == own)
        var disposition = CaptureDisposition()
        disposition.began(failed)
        disposition.ended(failed, Self.failedSave)
        let retry = ExportRequest(exports: .save, saving: own, command: "border", action: failed.action)
        #expect(disposition.requestOnReplacement(settings) == retry)
        settings.customActions = []
        #expect(disposition.requestOnReplacement(settings)?.saving == SavingSettings())
    }

    @Test func aCopyDoesNotMakeUpForAFailedSave() {
        var disposition = CaptureDisposition()
        disposition.began(request([.save, .copy]))
        #expect(disposition.isHandled)
        disposition.ended(request([.save, .copy]), Self.failedSave)
        #expect(!disposition.isHandled && disposition.requestOnReplacement(CaptureSettings()) != nil)
        disposition.ended(request(.copy), nil)
        #expect(!disposition.isHandled)
        disposition.began(request(.save))
        #expect(disposition.isHandled)
        disposition.ended(request(.save), nil)
        #expect(disposition.isHandled && disposition.failed.isEmpty)
    }
}
