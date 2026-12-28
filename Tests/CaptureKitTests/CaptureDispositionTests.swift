import Testing
@testable import CaptureKit

struct CaptureDispositionTests {
    @Test(arguments: TimeoutAction.allCases)
    func timeout(action: TimeoutAction) {
        #expect(CaptureDisposition().exportsOnTimeout(action) == action.exports)
        #expect(CaptureDisposition(saved: true).exportsOnTimeout(action) == [])
        #expect(CaptureDisposition(copied: true).exportsOnTimeout(action) == [])
    }

    @Test func replacement() {
        #expect(CaptureDisposition().exportsOnReplacement == [.save])
        #expect(CaptureDisposition(saved: true).exportsOnReplacement == [])
        #expect(CaptureDisposition(copied: true).exportsOnReplacement == [])
    }
}
