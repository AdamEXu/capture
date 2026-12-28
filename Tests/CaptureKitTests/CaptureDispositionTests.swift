import Testing
@testable import CaptureKit

struct CaptureDispositionTests {
    @Test(arguments: TimeoutAction.allCases)
    func timeout(action: TimeoutAction) {
        #expect(CaptureDisposition().exportsOnTimeout(action) == action.exports)
        #expect(CaptureDisposition(done: .save).exportsOnTimeout(action) == [])
        #expect(CaptureDisposition(done: .copy).exportsOnTimeout(action) == [])
    }

    @Test func replacement() {
        #expect(CaptureDisposition().exportsOnReplacement == [.save])
        #expect(CaptureDisposition(done: .save).exportsOnReplacement == [])
        #expect(CaptureDisposition(done: .copy).exportsOnReplacement == [])
    }
}
