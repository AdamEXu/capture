import AppKit

@MainActor
final class SetupAppDelegate: NSObject, NSApplicationDelegate {
    private let parent = getppid()
    private var parentExit: DispatchSourceProcess?
    private var showRequests: DispatchSourceSignal?
    private var controller: SetupWindowController?
    private var isTerminating = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let exitSource = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit, queue: .main)
        exitSource.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.parentDidExit() }
        }
        exitSource.resume()
        parentExit = exitSource
        guard parent != 1, getppid() == parent else { Self.exit(0) }

        let showSource = DispatchSource.makeSignalSource(signal: SetupProcess.requestSignal, queue: .main)
        showSource.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.controller?.show() }
        }
        showSource.resume()
        showRequests = showSource

        let controller = SetupWindowController(
            onClose: { DispatchQueue.main.async { Self.exit(0) } },
            onRelaunch: { Self.exit(SetupProcess.relaunchStatus) }
        )
        self.controller = controller
        controller.show()
    }

    // Only external quits get here, such as System Settings' Quit & Reopen or logout. The menu bar process
    // exits first so that anything relaunching the app once we are gone never finds it still running.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard getppid() == parent else { return .terminateNow }
        isTerminating = true
        kill(parent, SetupProcess.requestSignal)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    private func parentDidExit() {
        if isTerminating {
            NSApp.reply(toApplicationShouldTerminate: true)
        } else {
            Self.exit(0)
        }
    }

    private static func exit(_ status: Int32) -> Never {
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
        Darwin.exit(status)
    }
}
