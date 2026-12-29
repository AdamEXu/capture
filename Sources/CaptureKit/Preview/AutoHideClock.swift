import Foundation

struct AutoHideClock: Equatable, Sendable {
    enum PauseReason: Sendable { case hover, menu, drag, failure, alert, command }

    private var remaining: TimeInterval?
    private var runningSince: TimeInterval?
    private var reasons: Set<PauseReason> = []

    var fireTime: TimeInterval? {
        guard let remaining, let runningSince else { return nil }
        return runningSince + remaining
    }

    mutating func start(after delay: TimeInterval?, at now: TimeInterval) {
        remaining = delay
        runningSince = reasons.isEmpty ? now : nil
    }

    mutating func pause(for reason: PauseReason, at now: TimeInterval) {
        reasons.insert(reason)
        guard let since = runningSince else { return }
        remaining = remaining.map { max($0 - (now - since), 0) }
        runningSince = nil
    }

    mutating func resume(from reason: PauseReason, at now: TimeInterval) {
        guard reasons.remove(reason) != nil, reasons.isEmpty else { return }
        runningSince = now
    }
}
