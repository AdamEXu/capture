import Foundation
import Testing
@testable import capture

@MainActor
struct WhenIdleTests {
    @Test func aWaitingActionLetsLaterRunLoopBlocksRun() {
        // Swift Testing runs this on the main queue, where a run loop's own time limit never fires.
        let heartbeat = Timer(timeInterval: 0.02, repeats: true) { _ in }
        RunLoop.main.add(heartbeat, forMode: .default)
        defer { heartbeat.invalidate() }

        nonisolated(unsafe) var blockRan = false
        var ranDuringAction: Bool?
        CaptureApplication.whenIdle {
            spin(for: 1) { blockRan }
            ranDuringAction = blockRan
        }
        RunLoop.main.perform(inModes: [.default]) { blockRan = true }
        spin(for: 3) { ranDuringAction != nil }
        #expect(ranDuringAction == true)
    }

    private func spin(for seconds: TimeInterval, until isDone: () -> Bool) {
        let limit = Date(timeIntervalSinceNow: seconds)
        while !isDone(), limit.timeIntervalSinceNow > 0 {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
        }
    }
}
