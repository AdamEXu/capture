import AppKit
import Testing
@testable import capture

@MainActor
final class QuitDecisionTests {
    private var settle: ((Bool) -> Void)?
    private var setupClosed: (() -> Void)?
    private var closes = 0
    private var replies: [Bool] = []

    private func decide(waits: Bool, setupIsOpen: Bool) -> NSApplication.TerminateReply {
        QuitDecision.make(
            prepare: { self.settle = $0; return !waits },
            closeSetup: { self.setupClosed = $0; self.closes += 1; return setupIsOpen },
            reply: { self.replies.append($0) }
        )
    }

    @Test func quitsAtOnceWithNothingToWaitFor() {
        #expect(decide(waits: false, setupIsOpen: false) == .terminateNow)
        #expect(replies.isEmpty)
    }

    @Test func waitsForSetupToClose() {
        #expect(decide(waits: false, setupIsOpen: true) == .terminateLater)
        setupClosed?()
        #expect(replies == [true])
    }

    @Test func closesSetupOnlyAfterTheScreenshotsAreSettled() {
        #expect(decide(waits: true, setupIsOpen: true) == .terminateLater)
        #expect(closes == 0)
        settle?(true)
        #expect(closes == 1 && replies.isEmpty)
        setupClosed?()
        #expect(replies == [true])
    }

    @Test func aCancelledQuitLeavesSetupOpen() {
        #expect(decide(waits: true, setupIsOpen: true) == .terminateLater)
        settle?(false)
        #expect(closes == 0 && replies == [false])
    }

    @Test func repliesOnceSettledWithoutSetup() {
        #expect(decide(waits: true, setupIsOpen: false) == .terminateLater)
        settle?(true)
        #expect(replies == [true])
    }
}
