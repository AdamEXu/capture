import AppKit

let isSetupProcess = CommandLine.arguments.dropFirst().first == SetupProcess.argument
// SIGUSR1 and SIGUSR2 kill by default; ignore them before AppKit checks in, since the other process may signal us as soon as it sees us.
signal(SIGUSR1, SIG_IGN)
signal(SIGUSR2, SIG_IGN)

let app = isSetupProcess ? NSApplication.shared : CaptureApplication.shared
let delegate: NSApplicationDelegate = isSetupProcess ? SetupAppDelegate() : AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
