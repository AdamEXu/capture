import Testing
@testable import CaptureKit

struct AutoHideClockTests {
    @Test func firesAfterTheDelay() {
        var clock = AutoHideClock()
        #expect(clock.fireTime == nil)
        clock.start(after: 15, at: 100)
        #expect(clock.fireTime == 115)
    }

    @Test func neverHasNoFireTime() {
        var clock = AutoHideClock()
        clock.start(after: nil, at: 100)
        clock.pause(for: .hover, at: 101)
        clock.resume(from: .hover, at: 102)
        #expect(clock.fireTime == nil)
    }

    @Test func pausingKeepsTheRemainingTime() {
        var clock = AutoHideClock()
        clock.start(after: 15, at: 100)
        clock.pause(for: .hover, at: 105)
        #expect(clock.fireTime == nil)
        clock.resume(from: .hover, at: 200)
        #expect(clock.fireTime == 210)
        clock.pause(for: .hover, at: 208)
        clock.resume(from: .hover, at: 300)
        #expect(clock.fireTime == 302)
    }

    @Test func resumesOnlyWhenEveryReasonIsGone() {
        var clock = AutoHideClock()
        clock.start(after: 10, at: 0)
        clock.pause(for: .hover, at: 4)
        clock.pause(for: .menu, at: 5)
        clock.resume(from: .hover, at: 6)
        #expect(clock.fireTime == nil)
        clock.resume(from: .menu, at: 20)
        #expect(clock.fireTime == 26)
    }

    @Test func resumingWithoutAPauseChangesNothing() {
        var clock = AutoHideClock()
        clock.start(after: 10, at: 0)
        clock.resume(from: .drag, at: 5)
        #expect(clock.fireTime == 10)
    }

    @Test func restartUsesTheFullNewDelay() {
        var clock = AutoHideClock()
        clock.start(after: 10, at: 0)
        clock.start(after: 30, at: 8)
        #expect(clock.fireTime == 38)
        clock.pause(for: .hover, at: 10)
        clock.start(after: 5, at: 12)
        #expect(clock.fireTime == nil)
        clock.resume(from: .hover, at: 20)
        #expect(clock.fireTime == 25)
    }
}
