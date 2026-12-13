import AppKit

// Setup runs as a short-lived second process of the same bundle, so the window's one-time drawing
// caches and freed heap never stay resident in the menu bar process.
@MainActor
final class SetupProcess {
    static let argument = "--setup"
    static let relaunchStatus: Int32 = 64
    // Menu bar to setup: come to the front. Setup to menu bar: quit the app, setup exits right after.
    static let requestSignal = SIGUSR1

    private var process: Process?
    private var quitRequests: DispatchSourceSignal?
    private var terminationWaiters: [() -> Void] = []
    private var childFollowsQuit = false

    init() {
        let source = DispatchSource.makeSignalSource(signal: Self.requestSignal, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.childRequestedQuit() }
        }
        source.resume()
        quitRequests = source
    }

    func show() {
        if process == nil {
            launch()
        } else {
            bringToFront()
        }
    }

    // A child that has not checked in with LaunchServices yet is still starting and will activate itself.
    func bringToFront() {
        guard let process, process.isRunning,
              let child = NSRunningApplication(processIdentifier: process.processIdentifier) else { return }
        NSApp.yieldActivation(to: child)
        kill(process.processIdentifier, Self.requestSignal)
    }

    func terminate(then completion: @escaping () -> Void) -> Bool {
        guard let process, !childFollowsQuit else { return false }
        terminationWaiters.append(completion)
        guard process.isRunning else { return true }
        let pid = process.processIdentifier
        kill(pid, SIGTERM)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let process = self?.process, process.processIdentifier == pid, process.isRunning else { return }
            kill(pid, SIGKILL)
        }
        return true
    }

    private func launch() {
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = [Self.argument]
        process.environment = Self.launchEnvironment()
        process.terminationHandler = { [weak self] process in
            let status = process.terminationReason == .exit ? process.terminationStatus : -1
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.didExit(status: status) }
            }
        }
        if let bundleID = Bundle.main.bundleIdentifier {
            NSApp.yieldActivation(toApplicationWithBundleIdentifier: bundleID)
        }
        guard (try? process.run()) != nil else { return }
        self.process = process
    }

    private func didExit(status: Int32) {
        process = nil
        let waiters = terminationWaiters
        terminationWaiters = []
        guard waiters.isEmpty else {
            waiters.forEach { $0() }
            return
        }
        if status == Self.relaunchStatus {
            ScreenRecording.relaunch()
        } else {
            CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
        }
    }

    private func childRequestedQuit() {
        guard process != nil, terminationWaiters.isEmpty else { return }
        childFollowsQuit = true
        NSApp.terminate(nil)
    }

    // Spawned children inherit our environment, which lacks LSEnvironment when we were not started by LaunchServices.
    private static func launchEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        if let extra = Bundle.main.object(forInfoDictionaryKey: "LSEnvironment") as? [String: String] {
            environment.merge(extra) { _, new in new }
        }
        return environment
    }
}
