import AppKit

final class CaptureApplication: NSApplication {
    var isAwaitingQuitReply = false

    // While a quit waits for its reply, AppKit treats a second one as final and exits without asking.
    override func terminate(_ sender: Any?) {
        guard !isAwaitingQuitReply else { return }
        guard modalWindow == nil else { return Self.whenIdle { NSApp.terminate(nil) } }
        super.terminate(sender)
    }

    override func reply(toApplicationShouldTerminate shouldTerminate: Bool) {
        isAwaitingQuitReply = false
        super.reply(toApplicationShouldTerminate: shouldTerminate)
    }

    // Quitting can wait for a save or an alert. Waiting inside a main queue block would keep the save's own
    // completion from running, and waiting inside a modal session would keep its alert from being answered.
    // Waiting inside a run loop block would keep the blocks queued behind it, such as the next alert, from running.
    static func whenIdle(_ action: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { action() }
        }
        RunLoop.main.add(timer, forMode: .default)
    }
}

@MainActor
enum QuitDecision {
    // Setup is closed only once the screenshots are settled, so a cancelled quit leaves it open.
    static func make(
        prepare: (@escaping (Bool) -> Void) -> Bool,
        closeSetup: @escaping (@escaping () -> Void) -> Bool,
        reply: @escaping (Bool) -> Void
    ) -> NSApplication.TerminateReply {
        let isReady = prepare { quits in
            guard quits else { return reply(false) }
            if !closeSetup({ reply(true) }) { reply(true) }
        }
        guard isReady else { return .terminateLater }
        return closeSetup { reply(true) } ? .terminateLater : .terminateNow
    }
}
