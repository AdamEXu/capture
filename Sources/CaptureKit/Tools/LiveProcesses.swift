import AppKit
import Synchronization

// Children have sessions of their own, so none of them would end with capture.
final class LiveProcesses: Sendable {
    static let shared = {
        let live = LiveProcesses()
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in live.end() }
        return live
    }()

    private let signals = Mutex<[pid_t: Int32]>([:])

    func add(_ group: pid_t, signal: Int32) {
        signals.withLock { $0[group] = signal }
    }

    // Has to come before the leader is reaped, after which its id can belong to another process.
    func remove(_ group: pid_t) {
        signals.withLock { $0[group] = nil }
    }

    func end() {
        signals.withLock { signals in
            for (group, signal) in signals { kill(-group, signal) }
            signals = [:]
        }
    }
}
