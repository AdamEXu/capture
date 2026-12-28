import Foundation
import Testing
@testable import CaptureKit

@MainActor
struct RegionSessionTests {
    @Test func cancelCompletesOnceWithNil() {
        var results: [Capture?] = []
        let session = RegionSession(displays: [], date: Date()) { results.append($0) }
        #expect(session.isSelecting)
        session.cancel()
        #expect(!session.isSelecting)
        session.cancel()
        #expect(results.count == 1)
        #expect(results.first.map { $0 == nil } == true)
    }

    @Test func cancelAfterTheUserCancelledDoesNothing() {
        var completions = 0
        let session = RegionSession(displays: [], date: Date()) { _ in completions += 1 }
        session.overlayDidCancel()
        session.cancel()
        #expect(completions == 1)
    }
}
