import AppKit

let isSetupProcess = CommandLine.arguments.dropFirst().first == SetupProcess.argument
// SIGUSR1 kills by default; ignore it before AppKit checks in, since the other process may signal us as soon as it sees us.
signal(SIGUSR1, SIG_IGN)

let app = NSApplication.shared
let delegate: NSApplicationDelegate = isSetupProcess ? SetupAppDelegate() : AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
