import AppKit

enum AlertChoice: Sendable { case keep, discard }

struct CaptureAlert: Equatable, Sendable {
    let title: String
    let message: String

    static func unsaved(in folder: URL) -> CaptureAlert {
        let name = folder.path == SavingSettings.desktop ? "the Desktop" : "“\(folder.lastPathComponent)”"
        return CaptureAlert(title: "Keep this screenshot?", message: "It hasn't been saved. Keep saves it to \(name).")
    }

    static func exportFailed(_ failure: ExportFailure) -> CaptureAlert {
        if let reason = failure.save, reason != failure.command {
            CaptureAlert(title: "Couldn't save the screenshot", message: reason)
        } else if let reason = failure.command {
            CaptureAlert(title: "Couldn't run the command", message: reason)
        } else {
            CaptureAlert(title: "Couldn't copy the screenshot", message: failure.copy ?? "")
        }
    }

    @MainActor
    func makeAlert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "Keep")
        alert.addButton(withTitle: "Discard").hasDestructiveAction = true
        return alert
    }

    // Anything but Discard keeps the screenshot, including a modal session that was cut short.
    static func choice(for response: NSApplication.ModalResponse) -> AlertChoice {
        response == .alertSecondButtonReturn ? .discard : .keep
    }
}
